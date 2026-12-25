/// The dish a change to the week asks for ("till pasta utan räkor"), read by
/// the shared wish parser. Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/thrift_reader.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/plain_wish.dart';
import 'package:butlery/services/search/refusal_words.dart';
import 'package:butlery/services/search/wish_text.dart';

abstract final class WeekEditDish {
  /// "något annat", "en annan rätt": any other dish.
  static const _anyOther = {
    'nagot', 'nagon', 'nat', 'nan', 'annat', 'annan', 'andra', 'en', 'ett', //
    'ratt', 'ratter', 'nytt', 'ny', 'nya', 'helt', 'lite',
  };

  static final _word = RegExp(r'[a-zåäö0-9]+');

  /// The dish [text] names, or a [WeekEditRequest] that answers the sentence
  /// instead: a question, or more than one change.
  static (WantedDish?, WeekEditRequest?) read(String text, Lexicon lexicon) {
    final words = WishText.tokens(text).map(WishText.fold);
    if (words.any((w) => w.startsWith('ann') || w.startsWith('ny')) &&
        words.every(_anyOther.contains)) {
      return (const WantedDish(), null);
    }
    // The dish is read on its own: "{X} på {dag}" loses a dish with a tail
    // ("pasta utan nötter på tisdag" reads no day), B0 2026-12-19.
    final read = MenuConstraintParser.parse(text, lexicon);
    if (read.trace.allergyDoubts.isNotEmpty) {
      return (null, AllergyQuestion(read.trace.allergyDoubts.first));
    }
    if (read.eaterCounts.isNotEmpty ||
        read.dinnerDaysOff.isNotEmpty ||
        read.lunchboxDayChange != null ||
        read.dayPins.isNotEmpty) {
      return (null, const OneAtATime());
    }
    final subs = [for (final slot in read.slotRequests) ...slot.subRequests];
    if (subs.length > 1) return (null, const NotUnderstood());
    final base = subs.isEmpty ? const RecipeConstraint(count: 1) : subs.single;
    return (
      WantedDish(
        want: RecipeConstraint(
          count: 1,
          dietaryFree: {...base.dietaryFree, ...read.globalDietaryRequire},
          // A demand on one dish ("nötfri pasta") needs a trusted FREE, as a
          // dish in the wish does.
          allergenFree: {...base.allergenFree, ...read.globalAllergenAvoid},
          // The one dish they named, unlike a wish about the week: with no
          // cheap dish left the app says so.
          requiredTags: {
            ...base.requiredTags,
            if (base.cheap || read.cheapWeek) cheapTag,
          },
          excludedTags: {...base.excludedTags, ...wordsLeftOut(read, lexicon)},
          requiredCuisines: base.requiredCuisines,
          maxTimeMinutes: base.maxTimeMinutes ?? read.weekMaxTimeMinutes,
          proteinCategory: base.proteinCategory,
        ),
        unreadWords: [
          for (final entry in read.trace.notUnderstood)
            for (final m in _word.allMatches(entry)) m.group(0)!,
        ],
        text: text,
      ),
      null,
    );
  }

  /// Whether [text] refuses something apart from the dish it names: "kyckling,
  /// vi tål inte nötter". A no that is the dish's own ("pasta utan nötter",
  /// "nötfri pasta") is no more than the dish.
  static bool refusesMore(String text, Lexicon lexicon) {
    final nouns = DeniedFood.allergenNouns(lexicon);
    var ofTheDish = false;
    var afterComma = false;
    var before = '';
    for (final m in WishText.wordOrComma.allMatches(
      // Any other break parts two clauses as a comma does. The reader has
      // already made commas of sentence ends.
      WishText.plain(text).replaceAll(_break, ','),
    )) {
      final word = m.group(0)!;
      final folded = WishText.fold(word);
      if (word == ',') {
        afterComma = true;
        continue;
      }
      if (folded == 'utan') {
        // "Kyckling och utan nötter" may be about the week.
        if (afterComma || !ofTheDish && _joins(before)) return true;
        ofTheDish = true;
      } else if (_madeFree.hasMatch(folded)) {
        // [read] asks about one it does not know: "något räkfritt".
        if (afterComma) return true;
      } else if (afterComma && _isAllergen(folded, nouns) ||
          // "Mot kyckling och nötterna också".
          RefusalWords.additions.contains(folded) ||
          RefusalWords.noWords.contains(folded) ||
          RefusalWords.noStarts.any(folded.startsWith) ||
          RefusalWords.endsInNo(folded, lexicon) ||
          folded.startsWith('tal') ||
          folded.startsWith('klarar') ||
          isAllergyWord(word, lexicon)) {
        return true;
      } else if (ofTheDish &&
          !RefusalWords.joiners.contains(folded) &&
          !const {'tack', 'alls'}.contains(folded) &&
          !isFood(word, nouns, lexicon)) {
        return true;
      }
      before = folded;
    }
    return false;
  }

  /// "Menade du utan nötter?" when [text] names one allergen, otherwise that
  /// the app did not understand.
  static AllergyQuestion askAbout(String text, Lexicon lexicon) {
    final named = allergensIn(text, lexicon);
    return AllergyQuestion(
      AllergyDoubt(
        phrase: text,
        suggestedAllergen: named.length == 1 ? named.single : null,
      ),
    );
  }

  static Set<String> allergensIn(String text, Lexicon lexicon) {
    final nouns = DeniedFood.allergenNouns(lexicon);
    return {
      for (final word in WishText.tokens(text))
        ?allergenFreeKey(word, lexicon) ??
            allergyCompoundKey(word, lexicon) ??
            DeniedFood.allergenOf(WishText.fold(word), nouns),
    }..removeWhere(DeniedFood.isNoAllergen);
  }

  static bool _isAllergen(String folded, Map<String, String> nouns) {
    final allergen = DeniedFood.allergenOf(folded, nouns);
    return allergen != null && !DeniedFood.isNoAllergen(allergen);
  }

  static final _madeFree = RegExp(r'^.{2,}fri(?:tt?|a)?$');

  static final _break = RegExp(r'[;:()/|…•–—]|\s-|-\s');

  static bool _joins(String folded) =>
      RefusalWords.joiners.contains(folded) ||
      RefusalWords.markers.contains(folded);

  static bool isFood(String word, Map<String, String> nouns, Lexicon lexicon) {
    final folded = WishText.fold(word);
    return PlainWish.isFood(folded, nouns) ||
        RefusalWords.isNamed(folded) ||
        lexicon.of(LexiconCategory.formatStems).containsKey(word);
  }

  // "utan räkor" keeps the shellfish out by its verdict, which says more than
  // the word does.
  static Set<String> wordsLeftOut(ParsedMenuRequest read, Lexicon lexicon) {
    final nouns = DeniedFood.allergenNouns(lexicon);
    return {
      for (final word in read.globalExcludedTags)
        if (!read.globalAllergenAvoid.contains(
          DeniedFood.allergenNamed(WishText.fold(word), nouns),
        ))
          word,
    };
  }
}
