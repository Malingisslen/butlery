/// What a change of one day also says of the whole week: "byt tisdag till
/// pasta, vi tål inte nötter". The two parts are read as if each had been
/// written alone. Pure: no I/O.
library;

import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/week_edit_dish.dart';
import 'package:butlery/services/menu/parser/week_edit_refusal.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/wish_text.dart';

abstract final class WeekEditApart {
  /// The change [text], said after the day, makes when it says more than the
  /// new dish. Null when the dish is all it says, so the caller reads it so.
  ///
  /// [asOne] is [text] as one dish, without its sentence ends. [readAlone]
  /// reads a part as the field would on its own.
  static WeekEditRequest? read(
    String text, {
    required String asOne,
    required DayOfWeek day,
    required MealSlot slot,
    required Lexicon lexicon,
    required WeekEditRequest? Function(String part) readAlone,
  }) {
    final said = _trim(text);
    if (said.isEmpty) return null;
    // After "byt tisdag," a no is about the week and anything else a dish.
    final isParted = _edge.matchAsPrefix(text) != null;
    if (!WeekEditDish.refusesMore(said, lexicon) &&
        !(isParted && readAlone(said) is AvoidRequest)) {
      return null;
    }

    var before = 0;
    String? last;
    for (final m in _word.allMatches(said)) {
      final word = WishText.fold(m.group(0)!);
      final starts = last == null
          ? isParted || _startsAlone(word, lexicon)
          : _part.hasMatch(said.substring(before, m.start)) ||
                _joiners.contains(last) ||
                _startsAlone(word, lexicon) && !_binders.contains(last);
      last = word;
      before = m.end;
      if (!starts) continue;
      final dish = _dishBefore(said.substring(0, m.start));
      if (dish.isNotEmpty && WeekEditDish.refusesMore(dish, lexicon)) break;
      final rest = said.substring(m.start);
      final alone = readAlone(rest);
      if (alone is AllergyQuestion) return alone;
      if (alone is! AvoidRequest) continue;
      // "Pasta, utan lök" and "ris, inte pasta" say what the dish is to be.
      if (alone.allergens.isEmpty && alone.remembered.isEmpty) return null;
      return _joined(dish, rest, alone, asOne, day, slot, lexicon) ??
          WeekEditDish.askAbout(said, lexicon);
    }
    return _mayRefuseFood(said, lexicon)
        ? WeekEditDish.askAbout(said, lexicon)
        : null;
  }

  /// The swap to [dish], free of all that [week] is to be without. Null when
  /// it would leave out less than the sentence says no to.
  static WeekEditRequest? _joined(
    String dish,
    String rest,
    AvoidRequest week,
    String asOne,
    DayOfWeek day,
    MealSlot slot,
    Lexicon lexicon,
  ) {
    if (week.day != null || week.instead.text != null) return null;
    final (wanted, answer) = dish.isEmpty
        ? (const WantedDish(), null)
        : WeekEditDish.read(dish, lexicon);
    if (wanted == null) return answer is NotUnderstood ? null : answer;
    final want = AvoidRequest(
      week.allergens,
      words: week.words,
      tags: week.tags,
      instead: wanted,
    ).wantInstead;

    final nouns = DeniedFood.allergenNouns(lexicon);
    for (final word in WishText.tokens(rest)) {
      if (!WeekEditDish.isFood(word, nouns, lexicon)) continue;
      final allergen = DeniedFood.allergenOf(WishText.fold(word), nouns);
      if (!week.allergens.contains(allergen) && !week.words.contains(word)) {
        return null;
      }
    }
    // "Selleri/nötfri": the food read as the dish may be refused as well. In
    // "räkor, vi tål inte nötter" the no is a sentence of its own.
    final said = WishText.tokens(rest).map(WishText.fold);
    if (!_someone.contains(said.firstOrNull)) {
      final read = MenuConstraintParser.parse(asOne, lexicon);
      final named = WishText.tokens(
        dish,
      ).where((w) => !_joiners.contains(w) && !_binders.contains(w)).toSet();
      for (final doubt in read.trace.allergyDoubts) {
        if (WishText.tokens(doubt.phrase).any(named.contains)) {
          return AllergyQuestion(doubt);
        }
      }
    }
    final whole = WeekEditDish.read(_trim(asOne), lexicon).$1?.want;
    if (whole != null &&
        (!want.allergenFree.containsAll(whole.allergenFree) ||
            !want.excludedTags.containsAll(whole.excludedTags))) {
      return null;
    }
    return SwapRequest(
      day: day,
      slot: slot,
      want: want,
      unreadWords: wanted.unreadWords,
      dishText: wanted.text,
      week: week,
    );
  }

  /// "Inte så stark" refuses no food.
  static bool _mayRefuseFood(String text, Lexicon lexicon) {
    final nouns = DeniedFood.allergenNouns(lexicon);
    return WeekEditDish.allergensIn(text, lexicon).isNotEmpty ||
        WeekEditRefusal.speaksOfAllergy(text, lexicon) ||
        WishText.tokens(text).any(
          (word) =>
              WeekEditDish.isFood(word, nouns, lexicon) &&
              WeekEditRefusal.mayBeAllergyFood(word),
        );
  }

  static String _trim(String text) => text.replaceAll(_edge, '');

  static String _dishBefore(String text) =>
      _trim(_trim(text).replaceFirst(_lastJoiners, ''));

  static bool _startsAlone(String word, Lexicon lexicon) =>
      _someone.contains(word) ||
      const {'inga', 'ingen', 'inget'}.contains(word) ||
      word.startsWith('allerg') ||
      allergyCompoundKey(word, lexicon) != null;

  static final _word = RegExp(r'[^\s,;:()/|…•–—-]+');
  static final _part = RegExp(r'[,;:()/|…•–—]|\s-|-\s');
  static final _edge = RegExp(r'^[\s,;:()/|…•–—-]+|[\s,;:()/|…•–—-]+$');
  static final _lastJoiners = RegExp(
    r'(?:(?:^|[\s,])+(?:och|samt|men|för))+$',
  );

  static const _joiners = {'och', 'samt', 'men', 'for'};
  static const _someone = {
    'vi', 'jag', 'han', 'hon', 'hen', 'de', 'dom', 'man', 'mamma', 'pappa', //
    'sonen', 'dottern', 'barnen',
  };

  /// After one of these the words that follow are still about what came before:
  /// "pasta som vi tål", "pasta eftersom vi".
  static const _binders = {
    'som', 'att', 'eftersom', 'da', 'nar', 'om', 'med', 'till', 'utan', //
    'pa', 'i', 'av', 'mot', 'fran', 'an',
  };
}
