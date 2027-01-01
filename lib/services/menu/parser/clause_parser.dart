/// Per-clause parsing: what a clause counts, which meal it names, and whether
/// it is about dishes or the whole week. Called by [MenuConstraintParser] for
/// each clause after global extraction and clause splitting.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/count_reader.dart';
import 'package:butlery/services/menu/parser/food_search_terms.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';
import 'package:butlery/services/menu/parser/slot_builder.dart';
import 'package:butlery/services/menu/parser/week_wide.dart';

export 'package:butlery/services/menu/parser/count_reader.dart';
export 'package:butlery/services/menu/parser/slot_builder.dart'
    show extractModifierSet;

final _wordRe = RegExp(r'^([a-zåäö]+)');
final _tokenSplitRe = RegExp(r'[\s\-_]+');
final _pluralAdjectiveRe = RegExp(r'^[a-zåäö]+a(?![a-zåäö])');
final _whitespaceSplitRe = RegExp(r'\s+');

/// Whether [text] holds anything worth reporting as not understood — any
/// token that is neither a stopword nor a bare digit. A clause reduced to
/// only stopwords (the stray correction marker left by "Tre middagar,
/// nej.") carries no constraint meaning and must not pollute the trace.
///
/// Deliberately LOOSER than the token loop in [extractModifierSet], which also
/// drops tokens under 3 characters: at clause level a short real word IS
/// the whole utterance ("och öl" → clause "öl") and silently ignoring it
/// would remove the only feedback the user gets.
bool _hasReportableToken(String text) => text
    .split(_tokenSplitRe)
    .any(
      (tok) =>
          tok.isNotEmpty &&
          !wishStopWords.contains(tok) &&
          !isReadableNumber(tok),
    );

SlotRequest? parseClause(
  String clause,
  Lexicon lexicon,
  List<TraceEntry> understood,
  List<String> notUnderstood,
  List<String> warnings, {
  WeekWide? weekWide,
}) {
  final lead = takeLeadingPreference(clause);
  final said = lead.rest;
  var rest = said;
  if (rest.isEmpty) return null;

  final verbs = lexicon.of(LexiconCategory.verbObjectMap);
  final firstWord = _wordRe.firstMatch(rest)?.group(1);
  if (firstWord != null && verbs.containsKey(firstWord)) return null;

  var countResult = detectCount(rest, lexicon);
  if (countResult.isUnreadable) {
    notUnderstood.add(said);
    return null;
  }
  // "en vegetarisk veckomeny" is one week, not one dish.
  if (countResult.label != null && isOneWeek(rest)) {
    countResult = CountResult(count: 1, remaining: countResult.remaining);
  }
  final count = countResult.count;
  rest = countResult.remaining.trim();

  final mealResult = detectMealType(rest, lexicon);
  final mealType = mealResult.mealType;
  rest = mealResult.remaining.trim();

  // "minst 2 nötfria, 3 luncher": the allergy covers the lunches too. The word
  // stays in the clause, so its own dishes keep the stricter per-dish demand.
  if (lead.any && mealType == null && countResult.label != null) {
    weekWide?.allergenAvoid.addAll(allergenFreeKeysIn(rest, lexicon));
  }

  if (mealType == null && countResult.count == 1) {
    if (weekWide != null && countResult.label == null) {
      rest = takeWeekWide(rest, lexicon, weekWide, understood);
      if (rest.isEmpty) return null;
      if (!lead.any &&
          takeWeekLook(rest, lexicon, weekWide, understood, notUnderstood)) {
        return null;
      }
    }
    if (hasAnyModifier(rest, lexicon)) {
      if (countResult.label != null) weekWide?.countsDishes = true;
      return buildSlot(
        'middag',
        count,
        rest,
        lexicon,
        understood,
        notUnderstood,
        warnings,
        soft: lead.soft,
        grows: countResult.label == null,
      );
    }
    if (_hasReportableToken(rest)) notUnderstood.add(said);
    return null;
  }

  final effectiveMealType = mealType ?? 'middag';

  if (countResult.label != null) {
    weekWide?.countsDishes = true;
  } else if (weekWide != null &&
      !lead.any &&
      effectiveMealType == 'middag' &&
      _namesSeveral(mealResult.matchedStem, rest) &&
      takeWeekDinners(rest, lexicon, weekWide, understood, notUnderstood)) {
    return null;
  }

  if (countResult.label != null) {
    understood.add(
      TraceEntry(
        label:
            '${countResult.label} ${mealResult.matchedStem ?? effectiveMealType}',
        category: TraceCategory.count,
      ),
    );
  } else if (mealResult.matchedStem != null) {
    understood.add(
      TraceEntry(
        label: mealResult.matchedStem!,
        category: TraceCategory.mealType,
      ),
    );
  }

  return buildSlot(
    effectiveMealType,
    count,
    rest,
    lexicon,
    understood,
    notUnderstood,
    warnings,
    soft: lead.soft,
    grows: countResult.label == null,
  );
}

// "snabba middagar", "vegetariska recept": several dishes with no number.
bool _namesSeveral(String? stem, String rest) => switch (stem) {
  'middagar' || 'dinners' || 'rätter' || 'ratter' => true,
  'recept' => _pluralAdjectiveRe.hasMatch(rest),
  _ => false,
};

MealResult detectMealType(String input, Lexicon lexicon) {
  final stems = lexicon.of(LexiconCategory.mealStems);
  final s = input.trim();
  if (s.isEmpty) {
    return MealResult(mealType: null, remaining: s, matchedStem: null);
  }

  final wordMatch = _wordRe.firstMatch(s);
  if (wordMatch != null) {
    final word = wordMatch.group(1)!;
    final canonical = stems[word] ?? lexiconLookup(word, stems);
    if (canonical != null) {
      return MealResult(
        mealType: canonical,
        remaining: s.substring(wordMatch.end).trim(),
        matchedStem: word,
      );
    }
  }

  final tokens = s.split(_whitespaceSplitRe);
  for (int i = 0; i < tokens.length; i++) {
    final canonical = lexiconLookup(tokens[i], stems);
    if (canonical != null) {
      final remaining = [
        ...tokens.sublist(0, i),
        ...tokens.sublist(i + 1),
      ].join(' ').trim();
      return MealResult(
        mealType: canonical,
        remaining: remaining,
        matchedStem: tokens[i],
      );
    }
  }
  return MealResult(mealType: null, remaining: s, matchedStem: null);
}

bool hasAnyModifier(String fragment, Lexicon lexicon) {
  final tokens = fragment.split(_whitespaceSplitRe);
  if (tokens.any((tok) => allergenFreeKey(tok, lexicon) != null)) return true;
  if (tokens.any((tok) => tok.startsWith('snabb'))) return true;
  if (tokens.any((tok) => lookupFoodSearchTerm(tok) != null)) return true;
  final maps = [
    LexiconCategory.dietaryStems,
    LexiconCategory.cuisineStems,
    LexiconCategory.formatStems,
    LexiconCategory.themeStems,
  ];
  for (final cat in maps) {
    final map = lexicon.of(cat);
    for (final tok in tokens) {
      if (map.containsKey(tok)) return true;
    }
  }
  return false;
}

class MealResult {
  final String? mealType;
  final String remaining;
  final String? matchedStem;
  const MealResult({
    required this.mealType,
    required this.remaining,
    required this.matchedStem,
  });
}
