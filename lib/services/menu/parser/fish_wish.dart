/// Fish as a wished-for dish ("3 middagar med fisk", "fisk på tisdag").
/// Fish is an allergen, so no lexicon entry reads it as a dish. This path
/// reads it as one only when every word of the wish is a plain word from a
/// closed set, because the ways of saying no are open-ended. Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/food_search_terms.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';

const _genericFishWords = {'fisk', 'fiskrätt', 'fiskrätter'};
const _fishWords = {
  ..._genericFishWords,
  'lax',
  'torsk',
  'räkor',
  'räka',
  'rakor',
  'raka',
  'tofu',
  'skaldjur',
  'nötkött',
  'notkott',
  'fläsk',
  'flask',
};

const _fishAsDish = Lexicon({
  LexiconCategory.formatStems: {
    'fisk': 'fisk',
    'fiskrätt': 'fisk',
    'fiskrätter': 'fisk',
    'lax': 'lax',
    'torsk': 'torsk',
    'räkor': 'räkor',
    'räka': 'räkor',
    'rakor': 'räkor',
    'raka': 'räkor',
    'tofu': 'tofu',
    'skaldjur': 'skaldjur',
    'nötkött': 'nötkött',
    'notkott': 'nötkött',
    'fläsk': 'fläskkött',
    'flask': 'fläskkött',
  },
});

const _glueWords = {'med', 'på', 'pa', 'och', 'i', 'till', 'något', 'nagot'};

// The lexicon entries a plain word may come from, matched exactly: a fuzzy
// match would read an unknown word ("dödar") as a known one.
const _plainCategories = [
  LexiconCategory.numbers,
  LexiconCategory.mealStems,
  LexiconCategory.dayNames,
  LexiconCategory.formatStems,
  LexiconCategory.themeStems,
  LexiconCategory.cuisineStems,
  LexiconCategory.dietaryStems,
];

/// Phrases that say how strongly, how many or how the week should be and never
/// no to a food. "Minst" and "max" count only with their number: "minst fisk"
/// asks for as little fish as possible.
final _plainPhrases = RegExp(
  '(?<![a-zåäö0-9])(?:gärna|garna|helst|varav|storsparvecka|säkra\\s+kort'
  r'|minst(?=\s+(?:\d|(?:en|ett|två|tre|fyra|fem|sex|sju)(?![a-zåäö])))'
  r'|max\s+\d+\s*(?:minuter|min))(?![a-zåäö0-9])',
);

final _onlyPlainCharacters = RegExp(r'^[a-zåäö0-9\s,.]*$');
final _wordSplit = RegExp(r'[\s,.]+');
final _digits = RegExp(r'^[1-9]\d*$');
final _wordsRe = RegExp('[a-zåäö]+');

bool _isPlainWord(String word, Lexicon lexicon) =>
    !isAllergyWord(word, lexicon) &&
    !lexicon.of(LexiconCategory.allergenNounStems).containsKey(word) &&
    (_glueWords.contains(word) ||
        word.startsWith('snabb') ||
        _digits.hasMatch(word) ||
        lookupFoodSearchTerm(word) != null ||
        _plainCategories.any((c) => lexicon.of(c).containsKey(word)));

/// Whether [prompt] holds at least one fish/seafood dish word (at most one
/// generic "fisk" word) and otherwise only plain words, commas and full stops.
bool _isPlainFishWish(String prompt, Lexicon lexicon) {
  final typed = prompt.toLowerCase().replaceAll(_plainPhrases, ' ');
  if (!_onlyPlainCharacters.hasMatch(typed)) return false;
  var fish = 0;
  var genericFish = 0;
  for (final word in typed.split(_wordSplit)) {
    if (word.isEmpty) continue;
    if (_fishWords.contains(word)) {
      fish++;
      if (_genericFishWords.contains(word)) genericFish++;
    } else if (!_isPlainWord(word, lexicon)) {
      return false;
    }
  }
  return fish >= 1 && genericFish <= 1;
}

Iterable<RecipeConstraint> _demands(ParsedMenuRequest r) => [
  for (final s in r.slotRequests) ...s.subRequests,
  for (final p in r.dayPins) p.constraint,
];

bool _keepsAnythingOut(ParsedMenuRequest r) =>
    r.globalAllergenAvoid.isNotEmpty ||
    r.globalExcludedTags.isNotEmpty ||
    r.trace.allergyDoubts.isNotEmpty ||
    _demands(r).any((c) => c.allergenFree.isNotEmpty);

/// The first reading asks about any food beside "varav", which it does not know
/// as a harmless word. In a wish of plain words alone ([_isPlainFishWish])
/// there is no refusal for that question to be about.
bool _doubtsOnlyVarav(String prompt, ParsedMenuRequest strict) =>
    prompt.toLowerCase().contains('varav') &&
    strict.globalAllergenAvoid.isEmpty &&
    strict.globalExcludedTags.isEmpty &&
    _demands(strict).every((c) => c.allergenFree.isEmpty);

/// Whether [strict], the wish read with fish as no dish, left a fish word
/// unread in a plain wish that keeps nothing out, so it may be read again
/// with fish as a dish.
bool mayWishForFish(String prompt, ParsedMenuRequest strict, Lexicon lexicon) {
  final unread = [
    for (final entry in strict.trace.notUnderstood)
      for (final m in _wordsRe.allMatches(entry)) m.group(0)!,
  ];
  if (!unread.any(_fishWords.contains)) return false;
  if (_keepsAnythingOut(strict) && !_doubtsOnlyVarav(prompt, strict)) {
    return false;
  }
  return _isPlainFishWish(prompt, lexicon);
}

/// [lexicon] with the fish words read as the dish tag "fisk".
Lexicon withFishAsDish(Lexicon lexicon) => lexicon.mergedWith(_fishAsDish);

/// Whether the second reading understood every word, keeps nothing out and
/// asks nothing; otherwise the first reading stands.
bool readsFishSafely(ParsedMenuRequest withFish) =>
    withFish.trace.notUnderstood.isEmpty && !_keepsAnythingOut(withFish);
