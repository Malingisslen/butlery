/// A food someone wants gone from the week, in the "Vad vill du ändra?" field:
/// "ta bort räkorna", "byt ut löken på fredag mot kyckling", "ingen lök".
/// Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/week_edit_dish.dart';
import 'package:butlery/services/menu/parser/week_edit_places.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/refusal_words.dart';
import 'package:butlery/services/search/wish_text.dart';

/// A change that names a food instead of a day.
abstract final class WeekEditRefusal {
  /// What [text] after a change word ("ta bort", "byt ut") does to the food it
  /// names. Null when it names no food to take away, so the caller reads it as
  /// a change of a day.
  ///
  /// Every word must be a food or one that says nothing of its own; any other
  /// word is asked about, since it may change what is to go ("ta bort räkorna
  /// men inte laxen").
  static WeekEditRequest? ofFrame(
    String text,
    DayOfWeek? corrected,
    Lexicon lexicon,
    WeekEditPlaces places, {
    required bool isSwap,
    required bool withMeansTo,
  }) {
    // No vocabulary, so no word can be told from a food.
    if (places.days.isEmpty) return null;
    final at = places.placeAt(text);
    final rest = _trim(at?.rest ?? text);
    if (rest.isEmpty) return null;

    var object = rest;
    String? dish;
    if (isSwap) {
      final to = _dishAfter(rest, places, withMeansTo: withMeansTo);
      // "Byt tisdag till pasta" and "byt tisdag pasta" name the new dish.
      if (at != null && !at.owns && (to == null || to.$1.isEmpty)) return null;
      if (at != null && to != null && to.$1.isEmpty) return null;
      // "Byt fredag från räkor till kyckling".
      object = (to?.$1 ?? rest).replaceFirst(_from, '');
      dish = to?.$2;
    }
    var place = at;
    if (place == null) {
      if (places.placeIn(object) case final found?) {
        place = found;
        object = found.rest;
      } else if (dish != null) {
        if (places.placeIn(dish) case final found?) {
          place = found;
          dish = found.rest;
        }
      }
    }
    if (places.namesADay(object) || dish != null && places.namesADay(dish)) {
      return const OneAtATime();
    }

    final said = _Said.of(object, lexicon, places);
    if (said.foods.isEmpty && said.unknown == null) return null;
    // "Ta bort fredag utan räkor", "ta bort fredag för alltid".
    if (at != null && !at.owns && said.unknown != null) return null;
    // "Ta bort fredag och räkorna", "ta bort räkorna och vi blir 6".
    if (said.isJoinedToMore ||
        place == null && corrected != null ||
        said.unknown != null &&
            MenuConstraintParser.parse(
              text,
              lexicon,
            ).eaterCounts.isNotEmpty) {
      return const OneAtATime();
    }
    if (said.unknown case final words?) {
      return AllergyQuestion(AllergyDoubt(phrase: words));
    }

    // "Byt räkorna till lunch" names a meal but no day.
    if (dish != null && places.startsWithMeal(_trim(dish))) {
      return AllergyQuestion(AllergyDoubt(phrase: _trim(dish)));
    }

    var wanted = const WantedDish();
    if (dish != null && _trim(dish).isNotEmpty) {
      // Read with the dish, "vi tål inte nötter" would bind only the new one.
      if (WeekEditDish.refusesMore(dish, lexicon)) return const OneAtATime();
      final (read, instead) = WeekEditDish.read(_trim(dish), lexicon);
      if (read == null) return instead;
      wanted = read;
    }
    return _avoid(
      said.foods,
      lexicon,
      day: place == null ? null : corrected ?? place.day,
      meal: place?.meal,
      instead: wanted,
    );
  }

  /// A no without a change word: "inga räkor på fredag", "ingen lök". Null
  /// when [text] refuses no food, or says something more.
  static WeekEditRequest? ofSentence(
    String text,
    DayOfWeek? corrected,
    Lexicon lexicon,
    WeekEditPlaces places,
  ) {
    final place = places.placeIn(text);
    if (place != null) {
      if (places.namesADay(place.rest)) {
        final read = MenuConstraintParser.parse(text, lexicon);
        // "Inga räkor på fredag och inga nötter på lördag" keeps both out of
        // the week, so the days change nothing.
        final isForTheDays =
            read.globalAllergenAvoid.isEmpty &&
            read.globalExcludedTags.any(
              (w) => WeekEditDish.isFood(
                w,
                DeniedFood.allergenNouns(lexicon),
                lexicon,
              ),
            );
        return isForTheDays ? const OneAtATime() : null;
      }
      // "Nötter tål vi inte" holds on other days too, and in "utan ägg middag
      // på fredag och kyckling" the chicken is wanted.
      final isForTheDay =
          !place.isInside &&
          !WishText.tokens(text).any(
            (w) =>
                w.startsWith('tål') ||
                w.startsWith('klarar') ||
                isAllergyWord(w, lexicon),
          );
      final onDay = !isForTheDay
          ? null
          : _ofNo(
              _trim(place.rest),
              lexicon,
              day: corrected ?? place.day,
              meal: place.meal,
            );
      if (onDay != null) return onDay;
    }
    // A correction moves a day, and here there is none to move.
    return corrected != null ? null : _ofNo(text, lexicon);
  }

  static WeekEditRequest? _ofNo(
    String text,
    Lexicon lexicon, {
    DayOfWeek? day,
    MealSlot? meal,
  }) {
    final read = MenuConstraintParser.parse(text, lexicon);
    if (read.trace.allergyDoubts.isNotEmpty ||
        read.slotRequests.isNotEmpty ||
        read.dayPins.isNotEmpty ||
        read.eaterCounts.isNotEmpty ||
        read.dinnerDaysOff.isNotEmpty ||
        read.lunchboxDayChange != null ||
        read.globalDietaryRequire.isNotEmpty ||
        read.weekMaxTimeMinutes != null ||
        read.trace.notUnderstood.isNotEmpty) {
      return null;
    }
    final nouns = DeniedFood.allergenNouns(lexicon);
    final typed = WishText.tokens(text);
    final named = <String, Set<String>>{};
    final leftOut = WeekEditDish.wordsLeftOut(read, lexicon);
    for (final left in leftOut) {
      if (_saysNothing.contains(WishText.fold(left))) continue;
      // "Inga fler räkor".
      if (_more.contains(left)) continue;
      final word = typed.contains(left)
          ? left
          : typed.where((t) => _tagOf(t, lexicon) == left).firstOrNull;
      if (word == null || !WeekEditDish.isFood(word, nouns, lexicon)) {
        // "Inga räkor idag": not a day the field knows.
        return _otherTimes.contains(left)
            ? AllergyQuestion(AllergyDoubt(phrase: left))
            : null;
      }
      named.putIfAbsent(word, () => {}).addAll({if (word != left) left});
    }
    if (read.globalAllergenAvoid.isEmpty && named.isEmpty) return null;
    if (named.isNotEmpty && !_isOneList(text, nouns, lexicon)) return null;
    // Unknown words like "idag" are no longer put in globalExcludedTags
    // (BUT-2794), so check the typed words for other time words directly.
    for (final word in typed) {
      if (_otherTimes.contains(WishText.fold(word))) {
        return AllergyQuestion(AllergyDoubt(phrase: word));
      }
    }
    return _request(
      read.globalAllergenAvoid,
      named,
      day: day,
      meal: meal,
      isAllergy: speaksOfAllergy(text, lexicon),
    );
  }

  /// A named day narrows a food that is no allergen only. "Inga räkor på
  /// fredag" may be an allergy, so it is about the whole week.
  ///
  /// [named] holds each food that is no allergen with the dish tags it names.
  static AvoidRequest _request(
    Set<String> allergens,
    Map<String, Set<String>> named, {
    required DayOfWeek? day,
    required MealSlot? meal,
    WantedDish instead = const WantedDish(),
    bool isAllergy = false,
  }) {
    final mayBeAllergy =
        allergens.isNotEmpty || !named.keys.every(_isOnTheClosedList);
    return AvoidRequest(
      Set.unmodifiable(allergens),
      words: Set.unmodifiable(named.keys),
      tags: Set.unmodifiable({for (final tags in named.values) ...tags}),
      day: mayBeAllergy ? null : day,
      meal: mayBeAllergy ? null : meal,
      instead: instead,
      remembered: Set.unmodifiable({
        for (final MapEntry(key: food, value: tags) in named.entries)
          if (isAllergy || mayBeAllergyFood(food)) ...{food, ...tags},
      }),
    );
  }

  static bool _isOnTheClosedList(String food) =>
      _noAllergen.contains(DeniedFood.stem(WishText.fold(food)));

  /// Whether the week stays without [food] once it was taken away. A food on
  /// neither [_noAllergen] nor [_dishes] does: it may be an allergy the app has
  /// no name for ("ansjovis", "tahini", "bröd").
  static bool mayBeAllergyFood(String food) {
    if (_isOnTheClosedList(food)) return false;
    final folded = WishText.fold(food);
    return !_dishes.contains(DeniedFood.stem(folded)) &&
        !_dishes.contains(
          DeniedFood.stem(RefusalWords.nameBehind(folded) ?? folded),
        );
  }

  /// Whether [text] says that someone cannot eat what it names: "vi tål inte
  /// lök". Then "lök" is more than a matter of taste.
  static bool speaksOfAllergy(String text, Lexicon lexicon) =>
      WishText.tokens(text).any((word) {
        final folded = WishText.fold(word);
        return word.startsWith('tål') ||
            folded.startsWith('klarar') ||
            folded.contains('kanslig') ||
            isAllergyWord(word, lexicon) ||
            _illness.contains(folded) ||
            _illnessStarts.any(folded.startsWith) ||
            RefusalWords.endsInNo(folded, lexicon);
      });

  static const _illness = {
    'tal', 'sjuk', 'sjuka', 'illa', 'utslag', 'magont', 'ont', 'kliar', //
    'klia', 'klada', 'krakas', 'kraks', 'magknip', 'magkramp', 'diarre',
    'illamaende',
  };
  static const _illnessStarts = [
    'reager', 'svullna', 'svullen', 'anafyla', 'eksem', 'giftig', //
    'livsfarlig', 'dodlig',
  ];

  static WeekEditRequest _avoid(
    List<String> foods,
    Lexicon lexicon, {
    required DayOfWeek? day,
    required MealSlot? meal,
    required WantedDish instead,
  }) {
    final nouns = DeniedFood.allergenNouns(lexicon);
    final allergens = <String>{};
    final named = <String, Set<String>>{};
    for (final food in foods) {
      final read = MenuConstraintParser.parse('utan $food', lexicon);
      if (read.trace.allergyDoubts.isNotEmpty) {
        return AllergyQuestion(read.trace.allergyDoubts.first);
      }
      if (read.globalAllergenAvoid.isNotEmpty) {
        allergens.addAll(read.globalAllergenAvoid);
        continue;
      }
      // "Räkpastan" may stand in the week as "Pasta med räkor".
      final folded = WishText.fold(food);
      final made = DeniedFood.isPreparedIngredient(folded)
          ? null
          : DeniedFood.allergenOf(folded, nouns);
      if (made != null && !DeniedFood.isNoAllergen(made)) {
        return AllergyQuestion(
          AllergyDoubt(phrase: food, suggestedAllergen: made),
        );
      }
      named
          .putIfAbsent(food, () => {})
          .addAll(read.globalExcludedTags.difference({food}));
    }
    return _request(
      allergens,
      named,
      day: day,
      meal: meal,
      instead: instead,
    );
  }

  /// The text before and after "mot", "till" or, for "ersätt", "med". "Till
  /// lunch" is a meal.
  static (String, String)? _dishAfter(
    String text,
    WeekEditPlaces places, {
    required bool withMeansTo,
  }) {
    for (final m in _to.allMatches(text)) {
      if (m.group(1) == 'med' && !withMeansTo) continue;
      final after = text.substring(m.end);
      if (m.group(1) == 'till' &&
          places.startsWithMeal(after) &&
          places.placeAt(after) != null) {
        continue;
      }
      return (_trim(text.substring(0, m.start)), after);
    }
    return null;
  }

  static final _to = RegExp(
    r'(?<![a-zåäö0-9])(mot|till|med)(?![a-zåäö0-9])\s*',
  );

  static final _from = RegExp(r'^från\s+');

  static String _trim(String text) => text.replaceAll(_edgePunct, '');
  static final _edgePunct = RegExp(r'^[\s,–—-]+|[\s,–—-]+$');

  static String? _tagOf(String word, Lexicon lexicon) =>
      lexicon.of(LexiconCategory.formatStems)[word] ??
      lexicon.of(LexiconCategory.themeStems)[word];

  /// Whether a joiner or a no stands before every food of [text] but the first.
  /// "Utan ägg pasta" and "utan lök, mer fisk" want the last one.
  static bool _isOneList(
    String text,
    Map<String, String> nouns,
    Lexicon lexicon,
  ) {
    final words = WishText.tokens(text);
    var foods = 0;
    for (final (i, word) in words.indexed) {
      if (!WeekEditDish.isFood(word, nouns, lexicon) || foods++ == 0) continue;
      final before = WishText.fold(words[i - 1]);
      if (!RefusalWords.joiners.contains(before) &&
          !RefusalWords.joinedNo.contains(before)) {
        return false;
      }
    }
    return true;
  }

  /// Plain foods with none of the allergens the app tracks, which a named day
  /// may narrow. A closed list, since a food the app knows no allergen for may
  /// still have one ("tahini", "hummus").
  static final _noAllergen = {
    for (final food in const [
      'lök', 'rödlök', 'vitlök', 'purjo', 'purjolök', 'salladslök', //
      'schalottenlök', 'potatis', 'sötpotatis', 'morot', 'morötter', 'tomat',
      'gurka', 'paprika', 'chili', 'broccoli', 'blomkål', 'vitkål', 'rödkål',
      'grönkål', 'spetskål', 'kål', 'spenat', 'squash', 'zucchini',
      'aubergine', 'pumpa', 'svamp', 'champinjon', 'kantarell', 'majs',
      'rödbeta', 'rödbetor', 'palsternacka', 'fänkål', 'sparris', 'koriander',
      'persilja', 'dill', 'basilika', 'ingefära', 'citron', 'lime', 'apelsin',
      'äpple', 'ris', 'kött', 'nötkött', 'köttfärs', 'nötfärs', 'blandfärs',
      'fläsk', 'fläskkött', 'lammkött', 'kyckling', 'kycklingfile', 'kalkon',
    ])
      DeniedFood.stem(WishText.fold(food)),
  };

  /// What counts as a dish and not a food: the dishes of [RefusalWords] and a
  /// few more, a closed list like [_noAllergen]. Tacos are eaten again on
  /// another day of the same week, so "byt fredagens tacos" is not kept.
  static final _dishes = {
    for (final dish in RefusalWords.dishes.followedBy(const [
      'taco', 'köttbullar', 'köttbulle', 'hamburgare', 'burgare', //
    ]))
      DeniedFood.stem(WishText.fold(dish)),
  };

  /// Words beside a food that change nothing of what is to go.
  static const _saysNothing = {
    'all', 'allt', 'alla', 'hela', 'helt', 'alls', 'den', 'det', 'de', 'dem', //
    'har', 'dar', 'nagon', 'nagot', 'nagra', 'eventuella', 'tack', 'snalla',
    'nu', 'igen', 'veckan', 'menyn', 'veckomenyn', 'matsedeln',
  };
  static const _more = {'mer', 'fler'};
  static const _otherTimes = {'idag', 'ikväll', 'imorgon', 'imorron'};

  /// The week itself. "Från grytan" is left, since it names one dish.
  static final _ofTheWeek = RegExp(
    r'(?<![a-zåäö])(?:i|på|från|ur|för)\s+(?:(?:hela|den|här)\s+)*'
    r'(?:veckan|veckans\s+meny|menyn|veckomenyn|matsedeln)(?![a-zåäö])'
    r'|(?<![a-zåäö])(?:hela|den\s+här)\s+veckan(?![a-zåäö])',
  );

  /// What a dish may be called before "med räkor" says which one it is.
  static const _dishWords = {
    'ratt', 'ratten', 'ratter', 'ratterna', 'matratt', 'matratten', //
    'matratter', 'matratterna', 'mat', 'maten', 'recept', 'receptet',
    'recepten',
  };
  static const _holds = {'med', 'som', 'innehaller'};
}

/// What the words of a text name: its foods, and what it says from the first
/// word that may mean something else.
class _Said {
  const _Said(this.foods, this.unknown, {required this.isJoinedToMore});

  factory _Said.of(
    String text,
    Lexicon lexicon,
    WeekEditPlaces places,
  ) {
    final nouns = DeniedFood.allergenNouns(lexicon);
    final foods = <String>[];
    String? unknown;
    final words = [
      for (final m in WishText.wordOrComma.allMatches(
        WishText.plain(text.replaceAll(WeekEditRefusal._ofTheWeek, ' ')),
      ))
        m.group(0)!,
    ];
    var sawDishWord = false;
    var afterFood = false;
    for (final (i, word) in words.indexed) {
      final folded = WishText.fold(word);
      if (word == ',' || RefusalWords.joiners.contains(folded)) {
        afterFood = false;
        continue;
      }
      if (WeekEditRefusal._saysNothing.contains(folded)) continue;
      // "Alla rätter med räkor", but not "pasta med räkor".
      if (foods.isEmpty &&
          (WeekEditRefusal._dishWords.contains(folded) ||
              WeekEditRefusal._holds.contains(folded) ||
              // "Byt tor till pasta": "tor" may be Thursday.
              lexicon.of(LexiconCategory.dayNames).containsKey(word) ||
              places.startsWithMeal(word))) {
        sawDishWord = true;
        continue;
      }
      // Two foods with nothing between are not two that go: "lök från
      // fredagens gryta".
      if (WeekEditDish.isFood(word, nouns, lexicon) && !afterFood) {
        foods.add(word);
        afterFood = true;
      } else {
        unknown ??= words.skip(i).join(' ');
      }
    }
    bool isJoiner(String word) =>
        RefusalWords.joiners.contains(WishText.fold(word));
    return _Said(
      foods,
      unknown,
      isJoinedToMore:
          words.isNotEmpty &&
          !sawDishWord &&
          (isJoiner(words.first) || isJoiner(words.last)),
    );
  }

  final List<String> foods;
  final String? unknown;

  /// "Och räkorna", what is left of "fredag och räkorna".
  final bool isJoinedToMore;
}
