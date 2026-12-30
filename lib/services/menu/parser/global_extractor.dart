/// Extracts global constraints from the prompt: day pins, allergen negations,
/// skip-frukost markers. Called before clause splitting.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/menu/dislike_vocabulary.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/food_search_terms.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';
import 'package:butlery/services/menu/parser/trailing_allergy.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/plain_words.dart';
import 'package:butlery/services/search/refusal_words.dart';
import 'package:butlery/services/search/wish_text.dart';
import 'package:butlery/services/tagging/config/reserved_tags.dart';

String extractDayFormatPins(
  String working,
  Lexicon lexicon,
  List<DayPin> dayPins,
  List<TraceEntry> understood,
) {
  final dayNames = lexicon.of(LexiconCategory.dayNames);
  final formats = lexicon.of(LexiconCategory.formatStems);
  final dietary = lexicon.of(LexiconCategory.dietaryStems);
  final cuisines = lexicon.of(LexiconCategory.cuisineStems);
  final themes = lexicon.of(LexiconCategory.themeStems);

  var result = working;
  for (final dayEntry in dayNames.entries) {
    final dayWord = dayEntry.key;
    // Support both "måndag pasta" and "måndag: pasta"
    final pattern = RegExp(
      // swedish-boundary-ok: the \b is leading
      '\\b${RegExp.escape(dayWord)}[:\\s]+([a-zåäö]+)',
      caseSensitive: false,
    );
    for (final match in pattern.allMatches(result).toList()) {
      final next = match.group(1)!;
      // Cascading lookup: format → dietary → cuisine → theme → searchTerm
      final formatTag = formats[next];
      final dietaryTag = dietary[next];
      final cuisineTag = cuisines[next];
      final themeTag = themes[next];
      final searchTerm =
          (formatTag == null &&
              dietaryTag == null &&
              cuisineTag == null &&
              themeTag == null)
          ? lookupFoodSearchTerm(next)
          : null;
      if (formatTag == null &&
          dietaryTag == null &&
          cuisineTag == null &&
          themeTag == null &&
          searchTerm == null) {
        continue;
      }

      final weekday = int.tryParse(dayEntry.value) ?? 1;
      dayPins.add(
        DayPin(
          weekdayIndex: weekday,
          mealType: 'middag',
          constraint: RecipeConstraint(
            count: 1,
            requiredTags: {
              ?formatTag,
              ?themeTag,
            },
            dietaryFree: {?dietaryTag},
            requiredCuisines: {?cuisineTag},
            searchTerms: {?searchTerm},
            isSoft: endsWithPreference(result.substring(0, match.start)),
          ),
        ),
      );
      understood.add(
        TraceEntry(
          label: '$dayWord $next',
          category: TraceCategory.day,
        ),
      );
      final span = match.group(0)!;
      result = result.replaceFirst(span, ' ' * span.length);
    }
  }
  return result;
}

/// Extracts global dietary requirements from phrases like "bara vegetariskt",
/// "allt veganskt", "hela veckan vegetariskt".
String extractGlobalDietary(
  String working,
  Lexicon lexicon,
  Set<String> require,
  List<TraceEntry> understood,
) {
  final dietary = lexicon.of(LexiconCategory.dietaryStems);
  if (dietary.isEmpty) return working;

  const prefixes = ['bara ', 'allt ', 'enbart ', 'helt '];
  var result = working;

  for (final prefix in prefixes) {
    int searchFrom = 0;
    while (true) {
      final idx = result.indexOf(prefix, searchFrom);
      if (idx < 0) break;
      if (idx > 0 && isWordChar(result.codeUnitAt(idx - 1))) {
        searchFrom = idx + prefix.length;
        continue;
      }
      int cursor = idx + prefix.length;
      cursor = skipSpaces(result, cursor);
      final tok = readWord(result, cursor);
      if (tok == null) {
        searchFrom = idx + prefix.length;
        continue;
      }
      final key = dietary[tok];
      if (key == null) {
        searchFrom = idx + prefix.length;
        continue;
      }
      require.add(key);
      understood.add(
        TraceEntry(
          label: '$prefix$tok'.trim(),
          category: TraceCategory.dietary,
        ),
      );
      final spanEnd = cursor + tok.length;
      result =
          result.substring(0, idx) +
          ' ' * (spanEnd - idx) +
          result.substring(spanEnd);
      searchFrom = spanEnd;
    }
  }
  return result;
}

// Words after "inte" that say how, not what: "inte lagat på länge", "inte så
// starkt". They keep nothing out and are no allergy to ask about.
// Prepositions after a negation start a time or a place ("inte på fredag",
// "inte i helgen"), not a food. Articles are left out on purpose: "utan en
// massa ost" still asks.
const _notAFoodAfterNegation = {
  'på',
  'pa',
  'i',
  'om',
  'vid',
  'till',
  'från',
  'fran',
  'med',
  'av',
  'att',
  'så',
  'for',
  'för',
  'alls',
  'heller',
  'längre',
  'lagat',
  'lagade',
  'ätit',
  'åt',
  'gjort',
  'gjorde',
  'haft',
  'hade',
  'käkat',
  'testat',
  'provat',
  'varit',
};

// Time words that can follow a list ("ingen fisk, max 30 min"); the time
// rewrite leaves "max N min", the rest are the forms typed around it.
const _timeWords = {
  'max',
  'under',
  'högst',
  'inom',
  'min',
  'minuter',
  'minut',
};

/// Whether a word, after a separator in "ingen fisk, ...", starts the next
/// part of the wish instead of naming one more thing to leave out. Only
/// asked of a word that is no allergen, so an allergen is never one.
bool Function(String tok, String sep) _endsList(Lexicon lexicon) {
  final grammar = {
    ..._timeWords,
    ...lexicon.of(LexiconCategory.numbers).keys,
    ...lexicon.of(LexiconCategory.vagueQuantity).keys,
    ...lexicon.of(LexiconCategory.mealStems).keys,
    ...lexicon.of(LexiconCategory.dayNames).keys,
    ...lexicon.of(LexiconCategory.subdivisionWords).keys,
    // "inget jordnötter och baka bröd": a verb starts a wish of its own.
    ...lexicon.of(LexiconCategory.verbObjectMap).keys,
    // A negation of its own ("ingen fisk och inga nötter", "tål inte")
    // starts its own list.
    for (final neg in lexicon.of(LexiconCategory.negationWords).keys)
      neg.split(' ').first,
  };
  // "utan lök, vegetariskt" asks for a diet; "inte indiskt eller thai"
  // leaves both out, since "eller" after a negation keeps negating.
  final kinds = {
    ...lexicon.of(LexiconCategory.dietaryStems).keys,
    ...lexicon.of(LexiconCategory.cuisineStems).keys,
  };
  // A word straight after an unknown one, with no separator between, goes
  // on the same item ("rökt lax") unless it starts a time or a place.
  return (tok, sep) =>
      grammar.contains(tok) ||
      tok.startsWith('snabb') ||
      (sep != 'eller' && kinds.contains(tok)) ||
      (sep == ' ' && _notAFoodAfterNegation.contains(tok));
}

const _verbsInNegation = {'ha', 'äta'};

// The words that join a list like "och" ("allergisk mot nötter samt fisk").
const _andWords = ['och', 'samt', 'plus'];

/// Appliance / cooking-method nouns used in negations ("utan ugn",
/// "utan mikro", "utan grill") mapped directly to the real tagger tags so
/// they never depend on positive-wish vocabulary (BUT-2794).
const _negatedMethodTags = {
  'ugn': 'ugnsbakad',
  'ugnen': 'ugnsbakad',
  'grill': 'grillad',
  'grillen': 'grillad',
  'mikro': 'microugn',
  'micro': 'microugn',
  'mikrougn': 'microugn',
  'microugn': 'microugn',
  'mikrovågsugn': 'microugn',
  'mikrovagsugn': 'microugn',
};

String extractAllergenNegations(
  String working,
  Lexicon lexicon,
  Set<String> avoid,
  Set<String> excludeTags,
  List<TraceEntry> understood, {
  List<AllergyDoubt>? doubts,
  List<RefusedSpan>? refusedSpans,
}) {
  final negs = lexicon.of(LexiconCategory.negationWords).keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final nouns = lexicon.of(LexiconCategory.allergenNounStems);
  final formats = lexicon.of(LexiconCategory.formatStems);
  final themes = lexicon.of(LexiconCategory.themeStems);
  final cuisines = lexicon.of(LexiconCategory.cuisineStems);
  final endsList = _endsList(lexicon);
  final folded = DeniedFood.allergenNouns(lexicon);

  bool isKnownFoodOrTag(String tok) {
    if (ReservedTags.isReserved(tok)) return true;
    if (DislikeVocabulary.keys.contains(tok)) return true;
    final foldedTok = WishText.fold(tok);
    return PlainWords.made.contains(foldedTok) ||
        RefusalWords.isFood(foldedTok, folded) ||
        RefusalWords.isNamed(foldedTok);
  }

  var result = working;
  for (final neg in negs) {
    int searchFrom = 0;
    while (true) {
      final idx = result.indexOf(neg, searchFrom);
      if (idx < 0) break;
      if (idx > 0 && isWordChar(result.codeUnitAt(idx - 1))) {
        searchFrom = idx + neg.length;
        continue;
      }
      // A negation inside a longer word is not one: "ejder", "ingenting"
      // read as "ingen" + "ting".
      final end = idx + neg.length;
      if (end < result.length && isWordChar(result.codeUnitAt(end))) {
        searchFrom = end;
        continue;
      }
      int cursor = skipSpaces(result, end);
      // "vi vill inte ha fisk" reaches here as "inte ha fisk" once the
      // preamble has taken "vi vill", and "kan ej äta fisk" as written:
      // the verb belongs to the negation.
      final verb = readWord(result, cursor);
      if ((neg == 'inte' || neg == 'ej') && _verbsInNegation.contains(verb)) {
        cursor = skipSpaces(result, cursor + verb!.length);
      }
      bool found = false;
      int spanEnd = idx + neg.length;
      final first = cursor < result.length ? readWord(result, cursor) : null;
      if (first != null && _notAFoodAfterNegation.contains(first)) {
        searchFrom = idx + neg.length;
        continue;
      }
      String? sep;
      while (cursor < result.length) {
        final tok = readWord(result, cursor);
        if (tok == null) break;
        // "Utan ägg, och nötfritt": the "och" is no food to leave out.
        if (sep == ',' && (_andWords.contains(tok) || tok == 'eller')) {
          cursor = skipSpaces(result, cursor + tok.length);
          continue;
        }
        // "ingen kiwi, Lisa är allergisk", "ingen kiwi, min gäst är allergisk",
        // "ingen kiwi, allergisk mot den": stop before the allergy clause so
        // the person/pronoun is never swallowed as a food to exclude.
        if (sep != null && startsAllergyClause(result, cursor)) break;
        if (sep == null &&
            (neg.contains('allerg') ||
                neg.contains('intoler') ||
                neg.contains('överkänslig') ||
                neg.contains('overkanslig')) &&
            backRefPronouns.contains(tok)) {
          break;
        }
        // Check allergen nouns first, then format/theme/cuisine/method tags
        final nounKey = nouns[tok] ?? inflectedAllergenNoun(tok, lexicon);
        final freeKey = nounKey == null ? allergenFreeKey(tok, lexicon) : null;
        final allergenKey =
            nounKey ?? freeKey ?? allergyCompoundKey(tok, lexicon);
        final formatKey = formats[tok] ?? _negatedMethodTags[tok];
        final themeKey = themes[tok];
        final cuisineKey = cuisines[tok];
        if (allergenKey == null && sep != null && endsList(tok, sep)) break;
        // "utan fisk, nötfritt": after a comma the free-word starts a wish
        // of its own and is read there.
        if (freeKey != null && sep == ',') break;
        if (freeKey != null && doubts != null) {
          // "utan nötfritt", "inga nötfria": a negated free-word says no
          // twice, so the app asks rather than pick a reading (Malin
          // 2026-12-19). Nothing is kept out until the user answers.
          if (!doubts.any((d) => d.suggestedAllergen == freeKey)) {
            doubts.add(
              AllergyDoubt(phrase: '$neg $tok', suggestedAllergen: freeKey),
            );
          }
        } else if (allergenKey != null) {
          avoid.add(allergenKey);
          refusedSpans?.add((
            token: tok,
            allergen: allergenKey,
            start: cursor,
            end: cursor + tok.length,
          ));
          understood.add(
            TraceEntry(
              label: 'inget $tok',
              category: TraceCategory.allergen,
            ),
          );
        } else if (formatKey != null ||
            themeKey != null ||
            cuisineKey != null) {
          final tag = formatKey ?? themeKey ?? cuisineKey!;
          final named = DeniedFood.allergenNamed(WishText.fold(tok), folded);
          final isAllergen = named != null && !DeniedFood.isNoAllergen(named);
          excludeTags.add(tag);
          if (isAllergen) avoid.add(named);
          refusedSpans?.add((
            token: tok,
            allergen: isAllergen ? named : null,
            start: cursor,
            end: cursor + tok.length,
          ));
          understood.add(
            TraceEntry(
              label: 'inget $tok',
              category: isAllergen
                  ? TraceCategory.allergen
                  : cuisineKey != null && formatKey == null && themeKey == null
                  ? TraceCategory.cuisine
                  : TraceCategory.format,
            ),
          );
        } else {
          // Not a known lexicon tag — allow only real tags or known
          // ingredient/food words into globalExcludedTags so unknown words
          // never get a fake green confirmation chip (BUT-2794).
          const minIngredientWordLength = 3;
          if (tok.length < minIngredientWordLength) break;
          // "utan räkfritt", "utan lök, räkfritt": an allergy-shaped word
          // the list does not know is left unread, so the app asks.
          if (looksLikeAllergyWord(tok)) break;
          // "utan nöter": kept out as written, which matches no nut, so
          // the app asks rather than guess.
          final near = nearAllergenNoun(tok, lexicon);
          if (near != null && doubts != null) {
            doubts.add(
              AllergyDoubt(phrase: '$neg $tok', suggestedAllergen: near),
            );
          }
          // "utan räkor" keeps scampi and crab out too, as on an empty day.
          final named = DeniedFood.allergenNamed(WishText.fold(tok), folded);
          final isAllergen = named != null && !DeniedFood.isNoAllergen(named);
          final known = isAllergen || isKnownFoodOrTag(tok);
          if (known) {
            excludeTags.add(tok);
            if (isAllergen) avoid.add(named);
            understood.add(
              TraceEntry(
                label: 'inget $tok',
                category: isAllergen
                    ? TraceCategory.allergen
                    : TraceCategory.format,
              ),
            );
          } else if (doubts != null &&
              (neg.contains('allerg') ||
                  neg.contains('intoler') ||
                  neg.contains('överkänslig') ||
                  neg.contains('overkanslig')) &&
              !doubts.any((d) => d.phrase == '$neg $tok')) {
            // An unknown word in an allergy list ("allergic to lactose and
            // fish") must ask instead of being silently dropped, without
            // adding a fake green chip (BUT-2794 / BUT-2750).
            doubts.add(AllergyDoubt(phrase: '$neg $tok'));
          }
          // Always record the span so downstream safety checks (misspelled
          // risk foods, back-reference pronouns, trailing allergy) still see
          // it, and keep walking the list so an unknown word before an
          // allergen ("utan vegna, nötter") never drops the allergen.
          refusedSpans?.add((
            token: tok,
            allergen: isAllergen ? named : null,
            start: cursor,
            end: cursor + tok.length,
          ));
        }
        found = true;
        cursor += tok.length;
        spanEnd = cursor;
        // The list goes on after any item, an unknown ingredient too:
        // "utan fisk, ost och nötter" keeps the nuts out.
        final after = skipSpaces(result, cursor);
        if (after >= result.length) break;
        final and = _andWords.where((w) => result.startsWith('$w ', after));
        if (and.isNotEmpty) {
          sep = 'och';
          cursor = after + and.first.length + 1;
        } else if (result.startsWith('eller ', after)) {
          sep = 'eller';
          cursor = after + 6;
        } else if (result[after] == ',') {
          sep = ',';
          cursor = after + 1;
        } else if (allergenKey == null &&
            formatKey == null &&
            themeKey == null &&
            cuisineKey == null) {
          // "utan rökt lax och fisk": the next word is part of "rökt lax",
          // and the list goes on to the fish after it.
          sep = ' ';
          cursor = after;
        } else {
          break;
        }
        cursor = skipSpaces(result, cursor);
      }
      if (found) {
        result =
            result.substring(0, idx) +
            ' ' * (spanEnd - idx) +
            result.substring(spanEnd);
        searchFrom = spanEnd;
      } else {
        // "utan ål", or "utan" last: nothing was kept out, and the word may
        // be an allergy, so the wish is not used until the user answers.
        final phrase = first == null ? neg : '$neg $first';
        // "tål inte ål" is read before "inte ål": one question, not two.
        if (doubts != null && !doubts.any((d) => d.phrase.endsWith(phrase))) {
          doubts.add(AllergyDoubt(phrase: phrase));
        }
        searchFrom = idx + neg.length;
      }
    }
  }
  return result;
}

final _digitsRe = RegExp(r'^\d+$');

void sweepVerbObjects(
  String working,
  Lexicon lexicon,
  List<SlotRequest> slots,
  List<TraceEntry> understood, {
  List<String>? notUnderstood,
}) {
  final verbs = lexicon.of(LexiconCategory.verbObjectMap);
  if (verbs.isEmpty) return;

  for (final verbEntry in verbs.entries) {
    final verb = verbEntry.key;
    final tag = verbEntry.value;
    final pattern = RegExp(
      // swedish-boundary-ok: the \b is leading
      '\\b${RegExp.escape(verb)}\\s+([a-zåäö]+)'
      r'(?:\s+(\d+|en|två|tre|fyra|fem)\s*(?:dagar|gånger|ganger))?',
    );
    for (final match in pattern.allMatches(working)) {
      final qtyToken = match.group(2);
      int count = 1;
      if (qtyToken != null) {
        if (_digitsRe.hasMatch(qtyToken) && readWishNumber(qtyToken) == null) {
          notUnderstood?.add(match.group(0)!);
          continue;
        }
        count =
            int.tryParse(qtyToken) ??
            int.tryParse(
              lexicon.of(LexiconCategory.numbers)[qtyToken].orEmpty(),
            ) ??
            1;
      }
      final already = slots.any(
        (slot) => slot.subRequests.any((sub) => sub.requiredTags.contains(tag)),
      );
      if (already) continue;

      slots.add(
        SlotRequest(
          mealType: 'ovrigt',
          subRequests: [
            RecipeConstraint(count: count, requiredTags: {tag}),
          ],
        ),
      );
      understood.add(
        TraceEntry(
          label: '$tag × $count',
          category: TraceCategory.format,
        ),
      );
    }
  }
}
