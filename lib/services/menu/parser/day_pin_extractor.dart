/// "pasta på måndag", "italienskt på lördag", "söndagsmiddag med gryta": a
/// dish, cuisine, diet or theme the wish puts on one weekday. The reverse
/// order ("måndag pasta") is read by [extractDayFormatPins]. Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/food_search_terms.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';
import 'package:butlery/services/menu/parser/thrift_reader.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/wish_text.dart';

const _l = r'(?<![a-zåäö0-9])';
const _r = r'(?![a-zåäö0-9])';

// Short day forms that are also ordinary words.
const _notAsAbbreviation = {'man', 'son', 'tor', 'lor'};

// A day phrase ("på fredag") ends a list, so the look-back stops there.
const _stopsLookBack = {'på', 'pa', 'till', 'i', 'med', 'men'};

// How far back a list after a negation is followed, and how far a
// negation may stand from the dish without one ("inte ha fisk").
const _listLookBack = 6;
const _plainLookBack = 3;

// The lexicon's negations as word sequences ("vill inte ha", "allergisk
// mot").
List<List<String>> _negationPhrases(Lexicon lexicon) => [
  for (final key in lexicon.of(LexiconCategory.negationWords).keys)
    key.split(' '),
];

// Whether one of [negations] ends at word [end] (exclusive) of [plain].
bool _negationEndsAt(
  List<String> plain,
  int end,
  List<List<String>> negations,
) {
  for (final neg in negations) {
    if (end < neg.length) continue;
    var i = 0;
    while (i < neg.length && plain[end - neg.length + i] == neg[i]) {
      i++;
    }
    if (i == neg.length) return true;
  }
  return false;
}

List<String> _plainWords(String text) => [
  for (final w in text.trim().split(RegExp(r'\s+'))) w.replaceAll(',', ''),
];

// An allergen is never put on a day once the wish has said no to anything
// before it ("allergisk mot ägg, fisk på fredag", "äggallergi, fisk på
// fredag"): which food the negation reaches is guessed from word order, and
// a wrong guess serves the allergen. Left unpinned, the allergy rules keep
// it out or ask.
bool _anyNegationBefore(
  String before,
  List<List<String>> negations,
  Lexicon lexicon,
) {
  final plain = _plainWords(before);
  for (var end = plain.length; end > 0; end--) {
    if (_negationEndsAt(plain, end, negations)) return true;
  }
  return RegExp(
    '[a-zåäö]+',
  ).allMatches(before).any((m) => isAllergyWord(m.group(0)!, lexicon));
}

// Whether the dish right after [before] is left out rather than wished
// for: a negation shortly in front ("ingen pasta", "inte ha pasta"), or a
// list that one opened and "och"/"eller" goes on ("utan kött eller pasta
// på fredag"). A comma right before the dish starts a new wish ("utan
// nötter, pasta på fredag" pins the pasta).
bool _negatedBefore(String before, List<List<String>> negations) {
  final words = before.trim().split(RegExp(r'\s+'));
  final inList = words.last == 'och' || words.last == 'eller';
  final reach = inList ? _listLookBack : _plainLookBack;
  final plain = _plainWords(before);
  for (var end = words.length; end > 0 && words.length - end < reach; end--) {
    if (_negationEndsAt(plain, end, negations)) return true;
    if (_stopsLookBack.contains(plain[end - 1])) return false;
    if (!inList && words[end - 1].endsWith(',')) return false;
  }
  return false;
}

final _cheapBefore = RegExp('$_l(billig[at])\\s+\$');

String extractThingOnDayPins(
  String working,
  Lexicon lexicon,
  List<DayPin> dayPins,
  List<TraceEntry> understood,
) {
  final dayNames = {
    for (final e in lexicon.of(LexiconCategory.dayNames).entries)
      if (!_notAsAbbreviation.contains(e.key) && int.tryParse(e.value) != null)
        e.key: int.parse(e.value),
  };
  if (dayNames.isEmpty) return working;
  final dayAlt =
      (dayNames.keys.toList()..sort((a, b) => b.length.compareTo(a.length)))
          .map(RegExp.escape)
          .join('|');

  final shortDayAlt = dayNames.keys.where((d) => d.length == 3).join('|');
  final negations = _negationPhrases(lexicon);
  final nouns = lexicon.of(LexiconCategory.allergenNounStems);

  final formats = lexicon.of(LexiconCategory.formatStems);
  final themes = lexicon.of(LexiconCategory.themeStems);
  final dietary = lexicon.of(LexiconCategory.dietaryStems);
  final cuisines = lexicon.of(LexiconCategory.cuisineStems);
  final foldedAllergens = DeniedFood.allergenNouns(lexicon);

  // Each pattern: group 1 = day, group 2 = the thing; or swapped.
  final patterns = <(RegExp, bool, String)>[
    // middag på måndag med pasta
    (
      RegExp(
        '$_l(middag|lunch)(?:en)?\\s+(?:på|till)\\s+($dayAlt)(?:en)?\\s+(?:med\\s+)?([a-zåäö]+)$_r',
      ),
      true,
      'meal',
    ),
    // söndagsmiddag med gryta
    (
      RegExp(
        '$_l($dayAlt)s(?:middag|lunch)(?:en)?\\s+(?:med\\s+)?([a-zåäö]+)$_r',
      ),
      false,
      'compound',
    ),
    // pasta på måndag
    (
      RegExp(
        '$_l([a-zåäö]+)\\s+(?:på|till|i)\\s+(?:en\\s+)?($dayAlt)(?:en)?$_r',
      ),
      true,
      'thing-first',
    ),
    // pasta mån, soppa ons: a short day form needs no preposition
    (
      RegExp('$_l([a-zåäö]+)\\s+($shortDayAlt)$_r'),
      true,
      'thing-first',
    ),
  ];

  var result = working;
  for (final (re, _, kind) in patterns) {
    for (final m in re.allMatches(result).toList().reversed) {
      final String dayWord;
      final String thing;
      var mealType = 'middag';
      if (kind == 'meal') {
        mealType = m.group(1)! == 'lunch' ? 'lunch' : 'middag';
        dayWord = m.group(2)!;
        thing = m.group(3)!;
      } else if (kind == 'compound') {
        dayWord = m.group(1)!;
        thing = m.group(2)!;
      } else {
        thing = m.group(1)!;
        dayWord = m.group(2)!;
      }
      final format = formats[thing];
      final theme = themes[thing];
      final diet = dietary[thing];
      final cuisine = cuisines[thing];
      final searchTerm =
          (format == null && theme == null && diet == null && cuisine == null)
          ? lookupFoodSearchTerm(thing)
          : null;
      if (format == null &&
          theme == null &&
          diet == null &&
          cuisine == null &&
          searchTerm == null) {
        continue;
      }
      final before = result.substring(0, m.start);
      // A word whose dish tag names an allergen (or whose food carries an
      // allergen, e.g. lax/torsk/räkor) asks for that allergen.
      final namedAllergen = DeniedFood.allergenNamed(
        WishText.fold(thing),
        foldedAllergens,
      );
      final isAllergen =
          nouns[thing] != null ||
          inflectedAllergenNoun(thing, lexicon) != null ||
          nouns[format ?? theme] != null ||
          (namedAllergen != null && !DeniedFood.isNoAllergen(namedAllergen));
      if (isAllergen
          ? _anyNegationBefore(before, negations, lexicon)
          : _negatedBefore(before, negations)) {
        continue;
      }
      // "Billig pasta på fredag": the word is about that dish.
      final cheap = _cheapBefore.firstMatch(before);
      final start = cheap?.start ?? m.start;
      dayPins.add(
        DayPin(
          weekdayIndex: dayNames[dayWord]!,
          mealType: mealType,
          constraint: RecipeConstraint(
            count: 1,
            requiredTags: {?format, ?theme, if (cheap != null) cheapTag},
            dietaryFree: {?diet},
            requiredCuisines: {?cuisine},
            searchTerms: {?searchTerm},
            isSoft: endsWithPreference(before),
          ),
        ),
      );
      understood.add(
        TraceEntry(
          label: '${cheap == null ? '' : '${cheap.group(1)} '}$thing $dayWord',
          category: TraceCategory.day,
        ),
      );
      result = result.replaceRange(start, m.end, ' ' * (m.end - start));
    }
  }
  return result;
}
