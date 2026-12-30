/// The parts of a wish's clause that are about every dish of the week.
/// Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/food_search_terms.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';

final _timeRe = RegExp(
  r'(?:max|under|tar|på)?\s*(\d+)\s*(?:minuter|minut|min)(?![a-zåäö])',
);
final _tokenSplitRe = RegExp(r'[\s\-_]+');

/// What clauses with neither a count nor a meal say about the whole week:
/// in "5 middagar, nötfritt, max 20 min" the last two parts are about every
/// dish, not a sixth one.
class WeekWide {
  /// [singleDishWords] are the words the user put "något" or "mer" before:
  /// "något vegetariskt" asks for a dish, not a vegetarian week.
  WeekWide({this.singleDishWords = const {}});

  final Set<String> singleDishWords;
  final Set<String> allergenAvoid = {};
  int? maxTimeMinutes;

  /// Whether some part of the wish says how many dishes it wants.
  bool countsDishes = false;

  final List<_WeekLook> _looks = [];

  /// Whether a diet or "snabbt" on its own was read as about the whole week.
  bool get hasLook => _looks.isNotEmpty;

  /// Decides what each bare diet and "snabbt" is about, now that every clause
  /// is read: the whole week, or one dish when the wish also names a dish the
  /// diet rules out ("fisk och vegetariskt"). [dishWords] are the dish tags and
  /// unread words of the rest of the wish.
  ({Set<String> diets, List<SlotRequest> dishes}) settle(
    Set<String> dishWords,
  ) {
    final diets = <String>{};
    final dishes = <SlotRequest>[];
    for (final look in [..._looks]) {
      if (look.dishes != null ||
          look.diets.any((d) => ruledOutBy(d, dishWords))) {
        dishes.add(
          SlotRequest(
            mealType: 'middag',
            subRequests: [
              RecipeConstraint(
                count: look.dishes ?? 1,
                dietaryFree: look.diets,
                maxTimeMinutes: look.maxTimeMinutes,
              ),
            ],
          ),
        );
        _looks.remove(look);
        continue;
      }
      diets.addAll(look.diets);
      _limitTime(look.maxTimeMinutes);
    }
    return (diets: diets, dishes: dishes);
  }

  void _limitTime(int? minutes) {
    final current = maxTimeMinutes;
    if (minutes == null || (current != null && current <= minutes)) return;
    maxTimeMinutes = minutes;
  }
}

// [dishes] when the look says how many days it is about.
typedef _WeekLook = ({Set<String> diets, int? maxTimeMinutes, int? dishes});

const _meatWords = {
  'kött', 'köttet', 'köttfärs', 'köttfärssås', 'köttbullar', 'köttbull', //
  'kyckling',
  'biff',
  'biffar',
  'hamburgare',
  'korv',
  'falukorv',
  'prinskorv',
  'fläsk',
  'fläskkött', 'fläskfilé', 'bacon', 'skinka', 'kotletter', 'lamm', 'nötkött',
  'entrecote', 'bolognese', 'stroganoff', 'gulasch', 'schnitzel', 'pulled',
  'kebab',
};
const _fishWords = {'fisk', 'fiskrätt', 'lax', 'torsk', 'räkor', 'skaldjur'};

/// Whether a dish of [dishWords] cannot be [diet]: chicken is not vegetarian.
bool ruledOutBy(String diet, Set<String> dishWords) => switch (diet) {
  'vegetarisk' || 'vegansk' =>
    dishWords.any(_meatWords.contains) || dishWords.any(_fishWords.contains),
  'pescetarian' => dishWords.any(_meatWords.contains),
  _ => false,
};

final _singleDishRe = RegExp(
  r'(?<![a-zåäö])(?:mera|mer|mycket|mest|något|nagot|nåt|någon|nån|lite|ibland)'
  r'\s+([a-zåäö]+)',
);
final _wordRe = RegExp(r'[a-zåäö]+');

/// The words of [normalized], the wish before its fillers are taken away, that
/// stand right after "något", "mer" and the like.
Set<String> singleDishWordsIn(String normalized) => {
  for (final m in _singleDishRe.allMatches(normalized)) m.group(1)!,
};

/// Whether [clause] starts with "en" or "ett" and names the week or its menu.
bool isOneWeek(String clause) {
  final words = [for (final m in _wordRe.allMatches(clause)) m.group(0)!];
  return words.length > 1 &&
      (words.first == 'en' || words.first == 'ett') &&
      words.any((w) => w == 'vecka' || weekMenuWords.contains(w));
}

/// Takes [fragment] as about the whole week when all it says is a diet or
/// "snabbt" ("vegetariskt", "snabbt med barn"); the words it does not know are
/// reported. False leaves it to be read as a dish: "vegetarisk pasta",
/// "gärna vegetariskt", "något snabbt".
bool takeWeekLook(
  String fragment,
  Lexicon lexicon,
  WeekWide weekWide,
  List<TraceEntry> understood,
  List<String> notUnderstood, {
  int? maxTimeMinutes,
}) {
  final subdivisions = lexicon.of(LexiconCategory.subdivisionWords).keys;
  if (subdivisions.any(fragment.contains)) return false;
  if (_halfRe.hasMatch(fragment)) return false;
  final someDays = _someDaysRe.firstMatch(fragment);
  final dishes = someDays == null ? null : _countOf(someDays.group(1)!);
  // An unreadable number of days stays in the text and is reported.
  final said = someDays == null || dishes == null
      ? fragment
      : fragment.replaceFirst(someDays.group(0)!, ' ');

  final diets = <String>{};
  final entries = <TraceEntry>[];
  final unread = <String>[];
  var minutes = maxTimeMinutes;
  var afterLook = false;
  for (final tok in said.split(_tokenSplitRe).where((t) => t.isNotEmpty)) {
    if (weekWide.singleDishWords.contains(tok) ||
        preferenceWords.contains(tok) ||
        floorWords.contains(tok)) {
      return false;
    }
    final diet = tok.startsWith('snabb') ? null : dietLookup(tok, lexicon);
    if (diet != null) {
      diets.add(diet);
      entries.add(TraceEntry(label: tok, category: TraceCategory.dietary));
      afterLook = true;
      continue;
    }
    // BUT-2794: When an explicit time limit ("under 45 min") is already
    // present, let it govern instead of clamping down to 30 min.
    if (tok.startsWith('snabb')) {
      if (minutes == null) {
        minutes = 30;
        entries.add(
          const TraceEntry(
            label: 'snabba (max 30 min)',
            category: TraceCategory.time,
          ),
        );
      }
      afterLook = true;
      continue;
    }
    if (_namesDish(tok, lexicon)) return false;
    final noise =
        tok.length < 3 || wishStopWords.contains(tok) || isReadableNumber(tok);
    // "vegetarisk korv" is a dish the app does not know, not a week.
    if (!noise && afterLook) return false;
    if (!noise) unread.add(tok);
    afterLook = false;
  }
  if (diets.isEmpty && minutes == null) return false;
  if (entries.isEmpty && unread.isNotEmpty) return false;
  understood.addAll(entries);
  notUnderstood.addAll(unread);
  weekWide._looks.add(
    (diets: diets, maxTimeMinutes: minutes, dishes: dishes),
  );
  return true;
}

/// [takeWeekLook] for what stands beside "middagar" with no number:
/// "snabba middagar", "middagar på 20 minuter".
bool takeWeekDinners(
  String fragment,
  Lexicon lexicon,
  WeekWide weekWide,
  List<TraceEntry> understood,
  List<String> notUnderstood,
) {
  final own = WeekWide();
  final entries = <TraceEntry>[];
  final rest = takeWeekWide(fragment, lexicon, own, entries);
  // "nötfria middagar" stays a demand on the dish, which is the strict one.
  if (own.allergenAvoid.isNotEmpty) return false;
  if (!takeWeekLook(
    rest,
    lexicon,
    weekWide,
    entries,
    notUnderstood,
    maxTimeMinutes: own.maxTimeMinutes,
  )) {
    return false;
  }
  understood.addAll(entries);
  return true;
}

// "vegetariskt en dag", "snabbt 2 kvällar".
final _someDaysRe = RegExp(
  r'(?<![a-zåäö0-9])(\d+|en|ett par|par|två|tva|tre|fyra|fem|sex|sju|några|nagra)'
  r'\s+(?:dagar|dag|kvällar|kväll|gånger|gång)(?![a-zåäö])',
);
final _halfRe = RegExp(
  r'(?<![a-zåäö])(?:halva|hälften|halften)(?![a-zåäö])',
);

int? _countOf(String word) {
  final digits = _startsWithDigitRe.hasMatch(word);
  final count = digits
      ? readWishNumber(word)
      : const {
              'en': 1,
              'tre': 3,
              'fyra': 4,
              'fem': 5,
              'sex': 6,
              'sju': 7,
            }[word] ??
            2;
  return count?.clamp(1, 7);
}

final _startsWithDigitRe = RegExp(r'^\d');

bool _namesDish(String tok, Lexicon lexicon) =>
    allergenFreeKey(tok, lexicon) != null ||
    lexiconLookup(tok, lexicon.of(LexiconCategory.cuisineStems)) != null ||
    lexiconLookup(tok, lexicon.of(LexiconCategory.formatStems)) != null ||
    lexiconLookup(tok, lexicon.of(LexiconCategory.themeStems)) != null ||
    lookupFoodSearchTerm(tok) != null;

/// [fragment] without its week-wide parts, which go to [weekWide]: a time
/// limit ("max 20 min") and allergy-free words ("nötfritt").
String takeWeekWide(
  String fragment,
  Lexicon lexicon,
  WeekWide weekWide,
  List<TraceEntry> understood,
) {
  var rest = fragment;
  final timeMatch = _timeRe.firstMatch(rest);
  final minutes = timeMatch == null
      ? null
      : readWishNumber(timeMatch.group(1)!);
  if (minutes != null) {
    weekWide._limitTime(minutes);
    understood.add(
      TraceEntry(label: 'max $minutes min', category: TraceCategory.time),
    );
    rest = rest.replaceFirst(timeMatch!.group(0)!, ' ');
  }
  return takeWeekAllergens(rest, lexicon, weekWide, understood);
}

/// [fragment] without its allergy-free words ("nötfritt"), which go to
/// [weekWide].
String takeWeekAllergens(
  String fragment,
  Lexicon lexicon,
  WeekWide weekWide,
  List<TraceEntry> understood,
) {
  final kept = <String>[];
  for (final tok in fragment.split(_tokenSplitRe).where((t) => t.isNotEmpty)) {
    final allergen = allergenFreeKey(tok, lexicon);
    if (allergen == null) {
      kept.add(tok);
      continue;
    }
    weekWide.allergenAvoid.add(allergen);
    understood.add(TraceEntry(label: tok, category: TraceCategory.allergen));
  }
  return kept.join(' ').trim();
}
