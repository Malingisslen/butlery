/// Reads one change to the week on screen from the "Vad vill du ändra?" field
/// (V-53). Fixed rules on the shared wish parser, no AI and no I/O.
///
/// The field adds only the frame of a change ("byt {dag} till …", "ta bort
/// {dag}"); every food, diet, allergy and count word is read by
/// [MenuConstraintParser], so the wish field and this field share one
/// vocabulary. The text is never stored or logged.
library;

import 'package:butlery/models/menu/menu_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/text_normalizer.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/wish_text.dart';

// Dart's \b is ASCII-only, so Swedish words are bounded by lookarounds.
const _r = r'(?![a-zåäö0-9])';

// Short day forms that are also ordinary words, as the day-pin reader.
const _notAsAbbreviation = {'man', 'son', 'tor', 'lor'};

final _swapVerbRe = RegExp(
  '^(?:byt|byta|byter|ändra|andra|ersätt|ersatt|ersätta)(?:\\s+ut)?$_r\\s*',
);
final _removeVerbRe = RegExp('^(?:ta\\s+bort|stryk|radera)$_r\\s*');
final _dishPrepRe = RegExp('^(?:till|mot|med)$_r\\s*');
final _edgePunctRe = RegExp(r'^[\s,–—-]+|[\s,–—-]+$');
final _wordRe = RegExp(r'[a-zåäö0-9]+');

abstract final class WeekEditReader {
  /// Longer text is cut here before any pattern runs, the wish field's cap.
  static const int maxLength = MenuWishes.maxTextLength;

  /// Null for empty text.
  static WeekEditRequest? read(String text, Lexicon lexicon) {
    final clipped = text.length > maxLength
        ? text.substring(0, maxLength)
        : text;
    if (clipped.trim().isEmpty) return null;
    final words = _Vocabulary(lexicon);

    var s = stripSpokenFillers(normalize(clipped));
    s = stripPolitePreamble(
      s,
      lexicon.of(LexiconCategory.politePreamble).keys,
    );
    // "byt tisdag, nej onsdag, till pasta": the shared last-wins rule, with
    // the day names as its vocabulary.
    s = resolveSelfCorrections(s, exactVocabularies: [words.days.keys]);
    if (s.isEmpty) return const NotUnderstood();

    // An allergy word anywhere stops the sentence, whatever else it says.
    final whole = MenuConstraintParser.parse(s, lexicon);
    if (whole.trace.allergyDoubts.isNotEmpty) {
      return AllergyQuestion(whole.trace.allergyDoubts.first);
    }

    final (head, corrected) = _trailingDayCorrection(s, words);
    return _swap(head, corrected, lexicon, words) ??
        _remove(head, corrected, lexicon, words) ??
        _wholeSentence(head, corrected, lexicon);
  }

  // "byt tisdag till pasta, nej onsdag": a day after a correction word at the
  // end replaces the day of the change. The shared rule only resolves a
  // correction right after the word it corrects.
  static (String, DayOfWeek?) _trailingDayCorrection(
    String s,
    _Vocabulary words,
  ) {
    final m = words.trailingCorrection.firstMatch(s);
    if (m == null) return (s, null);
    final head = m.group(1)!.replaceAll(_edgePunctRe, '');
    if (head.isEmpty) return (s, null);
    return (head, words.days[m.group(2)!]);
  }

  static WeekEditRequest? _swap(
    String head,
    DayOfWeek? corrected,
    Lexicon lexicon,
    _Vocabulary words,
  ) {
    final verb = _swapVerbRe.firstMatch(head);
    if (verb == null) return null;
    final place = words.placeAt(head.substring(verb.end));
    if (place == null) return const NotUnderstood();
    final day = corrected ?? place.day;
    var dish = place.rest.replaceAll(_edgePunctRe, '');
    final prep = _dishPrepRe.firstMatch(dish);
    if (prep != null) dish = dish.substring(prep.end).trim();
    if (dish.isEmpty) return SwapRequest(day: day, slot: place.slot);
    if (words.namesADay(dish)) return const OneAtATime();

    // The dish is read on its own: "{X} på {dag}" loses a dish with a tail
    // ("pasta utan nötter på tisdag" reads no day), B0 2026-12-19.
    final read = MenuConstraintParser.parse(dish, lexicon);
    if (read.eaterCounts.isNotEmpty ||
        read.dinnerDaysOff.isNotEmpty ||
        read.lunchboxDayChange != null ||
        read.dayPins.isNotEmpty) {
      return const OneAtATime();
    }
    final subs = [for (final slot in read.slotRequests) ...slot.subRequests];
    if (subs.length > 1) return const NotUnderstood();
    final base = subs.isEmpty ? const RecipeConstraint(count: 1) : subs.single;
    return SwapRequest(
      day: day,
      slot: place.slot,
      want: RecipeConstraint(
        count: 1,
        dietaryFree: {...base.dietaryFree, ...read.globalDietaryRequire},
        // A demand on one dish ("nötfri pasta") needs a trusted FREE, as a
        // dish in the wish does.
        allergenFree: {...base.allergenFree, ...read.globalAllergenAvoid},
        requiredTags: base.requiredTags,
        excludedTags: {...base.excludedTags, ..._wordsLeftOut(read, lexicon)},
        requiredCuisines: base.requiredCuisines,
        maxTimeMinutes: base.maxTimeMinutes ?? read.weekMaxTimeMinutes,
        proteinCategory: base.proteinCategory,
      ),
      unreadWords: [
        for (final entry in read.trace.notUnderstood)
          for (final m in _wordRe.allMatches(entry)) m.group(0)!,
      ],
      dishText: dish,
    );
  }

  static WeekEditRequest? _remove(
    String head,
    DayOfWeek? corrected,
    Lexicon lexicon,
    _Vocabulary words,
  ) {
    final verb = _removeVerbRe.firstMatch(head);
    if (verb == null) return null;
    final place = words.placeAt(head.substring(verb.end));
    if (place == null) return const NotUnderstood();
    final rest = place.rest.replaceAll(_edgePunctRe, '');
    if (rest.isNotEmpty) {
      if (words.namesADay(rest)) return const OneAtATime();
      final read = MenuConstraintParser.parse(rest, lexicon);
      return _changeCount(read) > 0
          ? const OneAtATime()
          : const NotUnderstood();
    }
    return RemoveRequest(day: corrected ?? place.day, slot: place.slot);
  }

  // "utan räkor" keeps the shellfish out by its verdict, which says more than
  // the word does.
  static Set<String> _wordsLeftOut(ParsedMenuRequest read, Lexicon lexicon) {
    final nouns = DeniedFood.allergenNouns(lexicon);
    return {
      for (final word in read.globalExcludedTags)
        if (!read.globalAllergenAvoid.contains(
          DeniedFood.allergenNamed(WishText.fold(word), nouns),
        ))
          word,
    };
  }

  static int _changeCount(ParsedMenuRequest read) =>
      read.eaterCounts.length + (read.globalAllergenAvoid.isEmpty ? 0 : 1);

  // A sentence with no frame: a count or a week-wide "utan X". A wish for
  // dishes ("3 vegetariska middagar") is no change to the week.
  static WeekEditRequest _wholeSentence(
    String head,
    DayOfWeek? corrected,
    Lexicon lexicon,
  ) {
    final read = MenuConstraintParser.parse(head, lexicon);
    final changes = _changeCount(read);
    if (changes == 0) return const NotUnderstood();
    final more =
        read.slotRequests.isNotEmpty ||
        read.dayPins.isNotEmpty ||
        read.dinnerDaysOff.isNotEmpty ||
        read.lunchboxDayChange != null ||
        read.globalDietaryRequire.isNotEmpty ||
        read.weekMaxTimeMinutes != null ||
        (read.globalAllergenAvoid.isNotEmpty &&
            _wordsLeftOut(read, lexicon).isNotEmpty);
    if (changes > 1 || more) return const OneAtATime();
    if (read.eaterCounts.isNotEmpty) {
      final pin = read.eaterCounts.single;
      return CountRequest(
        day: corrected ?? DayOfWeek.values[pin.weekdayIndex - 1],
        slot: pin.mealType == 'lunch' ? MealSlot.lunch : MealSlot.middag,
        count: pin.count,
      );
    }
    if (corrected != null) return const NotUnderstood();
    return AvoidRequest(Set.unmodifiable(read.globalAllergenAvoid));
  }
}

/// Where a change lands, and the text after the words that said so.
class _Place {
  const _Place(this.day, this.slot, this.rest);

  final DayOfWeek day;
  final MealSlot slot;
  final String rest;
}

/// The day and meal words of the shared lexicon, as patterns for the frame.
class _Vocabulary {
  _Vocabulary(Lexicon lexicon)
    : days = {
        for (final e in lexicon.of(LexiconCategory.dayNames).entries)
          if (!_notAsAbbreviation.contains(e.key) &&
              _isoDay(e.value) != null &&
              RegExp(r'^[a-zåäö]+$').hasMatch(e.key))
            e.key: _isoDay(e.value)!,
      },
      _meals = {
        for (final e in lexicon.of(LexiconCategory.mealStems).entries)
          if ((e.value == 'lunch' || e.value == 'middag') &&
              RegExp(r'^[a-zåäö]+$').hasMatch(e.key))
            e.key: e.value == 'lunch' ? MealSlot.lunch : MealSlot.middag,
      } {
    final day = _alternation(days.keys);
    final meal = _alternation(_meals.keys);
    const on = r'(?:(?:på|pa)\s+)?';
    const dayEnd = r'(?:ens|en|s)?';
    const mealEnd = r'(?:ens|en)?';
    _mealFirst = RegExp(
      '^$on($meal)$mealEnd\\s+(?:på|pa|i)\\s+($day)$dayEnd$_r',
    );
    _compound = RegExp('^$on($day)s($meal)$mealEnd$_r');
    _dayFirst = RegExp('^$on($day)$dayEnd(?:\\s+($meal)$mealEnd)?$_r');
    _dayWord = RegExp('(?<![a-zåäö0-9])(?:$day)$dayEnd$_r');
    final markers = kCorrectionMarkers.map(RegExp.escape).join('|');
    trailingCorrection = RegExp(
      '^(.*?)[\\s,–—-]*(?:$markers)[\\s,–—-]+($day)$dayEnd\$',
    );
  }

  final Map<String, DayOfWeek> days;
  final Map<String, MealSlot> _meals;
  late final RegExp _mealFirst;
  late final RegExp _compound;
  late final RegExp _dayFirst;
  late final RegExp _dayWord;
  late final RegExp trailingCorrection;

  static DayOfWeek? _isoDay(String value) {
    final iso = int.tryParse(value);
    if (iso == null || iso < 1 || iso > 7) return null;
    return DayOfWeek.values[iso - 1];
  }

  static String _alternation(Iterable<String> words) {
    final sorted = words.toList()..sort((a, b) => b.length.compareTo(a.length));
    return sorted.map(RegExp.escape).join('|');
  }

  bool namesADay(String text) => _dayWord.hasMatch(text);

  /// "tisdag", "tisdagens middag", "lunch på onsdag", "lunchen på torsdag",
  /// "tisdagsmiddag" at the start of [text]; middag when no meal is said.
  _Place? placeAt(String text) {
    final t = text.trimLeft();
    if (days.isEmpty || _meals.isEmpty) return null;
    final mealFirst = _mealFirst.firstMatch(t);
    if (mealFirst != null) {
      return _Place(
        days[mealFirst.group(2)!]!,
        _meals[mealFirst.group(1)!]!,
        t.substring(mealFirst.end),
      );
    }
    final compound = _compound.firstMatch(t);
    if (compound != null) {
      return _Place(
        days[compound.group(1)!]!,
        _meals[compound.group(2)!]!,
        t.substring(compound.end),
      );
    }
    final dayFirst = _dayFirst.firstMatch(t);
    if (dayFirst != null) {
      final meal = dayFirst.group(2);
      return _Place(
        days[dayFirst.group(1)!]!,
        meal == null ? MealSlot.middag : _meals[meal]!,
        t.substring(dayFirst.end),
      );
    }
    return null;
  }
}
