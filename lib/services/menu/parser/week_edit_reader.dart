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
import 'package:butlery/services/menu/parser/week_edit_apart.dart';
import 'package:butlery/services/menu/parser/week_edit_dish.dart';
import 'package:butlery/services/menu/parser/week_edit_places.dart';
import 'package:butlery/services/menu/parser/week_edit_refusal.dart';
import 'package:butlery/services/menu/parser/wish_slips.dart';
import 'package:butlery/services/search/wish_text.dart';

// Dart's \b is ASCII-only, so Swedish words are bounded by lookarounds.
const _r = r'(?![a-zåäö0-9])';

final _swapVerbRe = RegExp(
  '^(?:byt|byta|byter|ändra|andra|ersätt|ersatt|ersätta)(?:\\s+ut)?$_r\\s*',
);
final _removeVerbRe = RegExp('^(?:ta\\s+bort|stryk|radera)$_r\\s*');
final _dishPrepRe = RegExp('^(?:till|mot|med)$_r\\s*');
final _edgePunctRe = RegExp(r'^[\s,–—-]+|[\s,–—-]+$');

abstract final class WeekEditReader {
  /// Longer text is cut here before any pattern runs, the wish field's cap.
  static const int maxLength = MenuWishes.maxTextLength;

  /// Null for empty text. [isOwnTitle] tells whether a dish as typed is the
  /// name of one of the user's recipes: "Pannkakor (mjölkfria)" is one dish,
  /// and says nothing of the week.
  static WeekEditRequest? read(
    String text,
    Lexicon lexicon, {
    bool Function(String dish)? isOwnTitle,
  }) {
    final clipped = text.length > maxLength
        ? text.substring(0, maxLength)
        : text;
    if (clipped.trim().isEmpty) return null;
    final request = _read(clipped, lexicon, isOwnTitle);
    if (request is! NotUnderstood && request is! AllergyQuestion) {
      return request;
    }
    // "byt tisdga till pasta": the frame needs the day spelled right, and
    // takes "tisdga" for a food to be taken away.
    final wish = WishSlips(
      lexicon,
      (text, words) =>
          MenuConstraintParser.parse(text, words, readsSlips: false),
    );
    final slips = switch (request) {
      AllergyQuestion(:final doubt) => [
        for (final day in wish.daysIn(clipped))
          if (doubt.phrase.contains(day.typed)) day,
      ],
      _ => {
        for (final slip in [
          ...wish.daysIn(clipped),
          ...wish.read(clipped).trace.slips,
        ])
          slip.typed: slip,
      }.values.toList(),
    };
    return slips.isEmpty
        ? request
        : _read(WishSlips.applyTo(clipped, slips), lexicon, isOwnTitle);
  }

  static WeekEditRequest _read(
    String clipped,
    Lexicon lexicon,
    bool Function(String dish)? isOwnTitle,
  ) {
    final words = WeekEditPlaces(lexicon);

    final s = _clean(clipped, lexicon, words);
    if (s.isEmpty) return const NotUnderstood();
    final request = _readClean(clipped, s, lexicon, words, isOwnTitle);
    return request is AllergyQuestion
        ? _sureGuess(request, s, lexicon)
        : request;
  }

  /// A yes to a question keeps out the guessed allergen and nothing else, so
  /// "utan nötter och mjökl" is asked about without a guess: the yes would
  /// forget the nuts.
  static AllergyQuestion _sureGuess(
    AllergyQuestion question,
    String text,
    Lexicon lexicon,
  ) {
    final guess = question.doubt.suggestedAllergen;
    if (guess == null) return question;
    final read = MenuConstraintParser.parse(text, lexicon);
    final more =
        read.trace.allergyDoubts.length > 1 ||
        read.trace.allergyDoubts.any(
          (d) => (d.suggestedAllergen ?? guess) != guess,
        ) ||
        read.globalAllergenAvoid.any((allergen) => allergen != guess) ||
        WeekEditDish.wordsLeftOut(
          read,
          lexicon,
        ).any((word) => !question.doubt.phrase.contains(word));
    return more
        ? AllergyQuestion(AllergyDoubt(phrase: question.doubt.phrase))
        : question;
  }

  static WeekEditRequest _readClean(
    String clipped,
    String s,
    Lexicon lexicon,
    WeekEditPlaces words,
    bool Function(String dish)? isOwnTitle,
  ) {
    final (head, corrected) = _trailingDayCorrection(s, words);
    final goes = _takesFoodAway(head, corrected, lexicon, words);
    // [normalize] drops the end of a sentence, so "byt räkorna mot kyckling.
    // Utan nötter." came out as one dish. Here the ends are kept as commas.
    final (partedHead, partedDay) = _trailingDayCorrection(
      _clean(clipped.replaceAll(_sentenceEnd, ', '), lexicon, words),
      words,
    );
    if (goes is AvoidRequest &&
        _takesFoodAway(partedHead, partedDay, lexicon, words)
            is! AvoidRequest) {
      return const OneAtATime();
    }
    if (goes != null) return goes;

    final apart = _swapAndMore(
      partedHead,
      partedDay,
      head,
      lexicon,
      words,
      isOwnTitle,
    );
    if (apart != null) return apart;

    // An allergy word anywhere stops the sentence, whatever else it says.
    final whole = MenuConstraintParser.parse(s, lexicon);
    if (whole.trace.allergyDoubts.isNotEmpty) {
      return AllergyQuestion(whole.trace.allergyDoubts.first);
    }

    return _swap(head, corrected, lexicon, words) ??
        _remove(head, corrected, lexicon, words) ??
        _wholeSentence(head, corrected, lexicon, words);
  }

  static final _sentenceEnd = RegExp(r'[.!?\n\r\u2028\u2029]+');

  static String _clean(String text, Lexicon lexicon, WeekEditPlaces words) {
    final said = stripPolitePreamble(
      // "Mandel och selleri-fritt" is one list, as "sellerifritt" is.
      stripSpokenFillers(
        WishText.joinEndings(normalize(text)),
      ).replaceAll(_edgePunctRe, ''),
      lexicon.of(LexiconCategory.politePreamble).keys,
    );
    // "byt tisdag, nej onsdag, till pasta": the shared last-wins rule, with
    // the day names as its vocabulary.
    return resolveSelfCorrections(said, exactVocabularies: [words.days.keys]);
  }

  // "byt tisdag till pasta, nej onsdag": a day after a correction word at the
  // end replaces the day of the change. The shared rule only resolves a
  // correction right after the word it corrects.
  static (String, DayOfWeek?) _trailingDayCorrection(
    String s,
    WeekEditPlaces words,
  ) {
    final m = words.trailingCorrection.firstMatch(s);
    if (m == null) return (s, null);
    final head = m.group(1)!.replaceAll(_edgePunctRe, '');
    if (head.isEmpty) return (s, null);
    return (head, words.days[m.group(2)!]);
  }

  // "Ta bort räkorna", "byt ut löken mot kyckling", before the sentence is
  // read as a whole: there "byt ut räkorna" is a no the wish cannot read.
  static WeekEditRequest? _takesFoodAway(
    String head,
    DayOfWeek? corrected,
    Lexicon lexicon,
    WeekEditPlaces places,
  ) {
    final swap = _swapVerbRe.firstMatch(head);
    final verb = swap ?? _removeVerbRe.firstMatch(head);
    if (verb == null) return null;
    return WeekEditRefusal.ofFrame(
      head.substring(verb.end),
      corrected,
      lexicon,
      places,
      isSwap: swap != null,
      withMeansTo: head.startsWith('ers'),
    );
  }

  // "Byt tisdag till pasta. Vi tål inte nötter." [asOne] is [head] with its
  // sentence ends dropped.
  static WeekEditRequest? _swapAndMore(
    String head,
    DayOfWeek? corrected,
    String asOne,
    Lexicon lexicon,
    WeekEditPlaces words,
    bool Function(String dish)? isOwnTitle,
  ) {
    final whole = _dishOfSwap(asOne, words);
    if (whole == null) return null;
    // "Lunch. På onsdag till pasta" names its day once the end is dropped.
    final (place, text) = _dishOfSwap(head, words) ?? whole;
    if (words.namesADay(text) || (isOwnTitle?.call(text) ?? false)) return null;
    return WeekEditApart.read(
      text,
      asOne: whole.$2,
      day: corrected ?? place.day,
      slot: place.slot,
      lexicon: lexicon,
      readAlone: (part) => read(part, lexicon),
    );
  }

  // What stands after the day of a swap, with the signs before it.
  static (WeekEditPlace, String)? _dishOfSwap(
    String head,
    WeekEditPlaces words,
  ) {
    final verb = _swapVerbRe.firstMatch(head);
    if (verb == null) return null;
    final place = words.placeAt(
      head.substring(verb.end).replaceFirst(_edgePunctRe, ''),
    );
    if (place == null) return null;
    final prep = _dishPrepRe.firstMatch(
      place.rest.replaceAll(_edgePunctRe, ''),
    );
    return (
      place,
      prep == null
          ? place.rest
          : place.rest.substring(place.rest.indexOf(prep.input) + prep.end),
    );
  }

  static WeekEditRequest? _swap(
    String head,
    DayOfWeek? corrected,
    Lexicon lexicon,
    WeekEditPlaces words,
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

    final (wanted, instead) = WeekEditDish.read(dish, lexicon);
    if (wanted == null) return instead;
    return SwapRequest(
      day: day,
      slot: place.slot,
      want: wanted.want,
      unreadWords: wanted.unreadWords,
      dishText: wanted.text,
    );
  }

  static WeekEditRequest? _remove(
    String head,
    DayOfWeek? corrected,
    Lexicon lexicon,
    WeekEditPlaces words,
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

  static int _changeCount(ParsedMenuRequest read) =>
      read.eaterCounts.length + (read.globalAllergenAvoid.isEmpty ? 0 : 1);

  // A sentence with no frame: a count or a week-wide "utan X". A wish for
  // dishes ("3 vegetariska middagar") is no change to the week.
  static WeekEditRequest _wholeSentence(
    String head,
    DayOfWeek? corrected,
    Lexicon lexicon,
    WeekEditPlaces places,
  ) {
    final refusal = WeekEditRefusal.ofSentence(
      head,
      corrected,
      lexicon,
      places,
    );
    if (refusal != null) return refusal;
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
            WeekEditDish.wordsLeftOut(read, lexicon).isNotEmpty);
    if (changes > 1 || more) return const OneAtATime();
    if (read.eaterCounts.isNotEmpty) {
      final pin = read.eaterCounts.single;
      final count = pin.count;
      if (count == null) return const NotUnderstood();
      return CountRequest(
        day: corrected ?? DayOfWeek.values[pin.weekdayIndex - 1],
        slot: pin.mealType == 'lunch' ? MealSlot.lunch : MealSlot.middag,
        count: count,
      );
    }
    if (corrected != null) return const NotUnderstood();
    return AvoidRequest(Set.unmodifiable(read.globalAllergenAvoid));
  }
}
