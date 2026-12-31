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

part 'allergen_negations.dart';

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
