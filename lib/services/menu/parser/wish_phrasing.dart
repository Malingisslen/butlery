/// Rewrites the everyday ways a wish is worded into the few forms the rest of
/// the parser reads: "under 30 minuter", "max en halvtimme" and "går på en
/// kvart" all become "max N min", and framing like "vi tål inte" or "min
/// dotter är nötallergiker" loses the words that say who. Pure: no I/O.
///
/// Allergy words are never rewritten into other words here; the rules only
/// remove the framing around them or fix the time phrase beside them.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';
import 'package:butlery/services/search/refusal_rewrites.dart';

// Dart's \b is ASCII-only, so Swedish words are bounded by lookarounds.
const _l = r'(?<![a-zåäö0-9])';
const _r = r'(?![a-zåäö0-9])';

const _hourWords = {
  'en': 60,
  'ett': 60,
  '1': 60,
  'två': 120,
  '2': 120,
  'tre': 180,
  '3': 180,
};

const _timeLead =
    r'(?:inte\s+mer\s+än|inte\s+längre\s+än|inte\s+över|högst|som\s+mest|'
    r'tar\s+max|max|under|inom|på\s+under|på\s+max|på|tar)';

final _minutes = RegExp('$_l$_timeLead\\s+(\\d+)\\s*(?:minuter|minut|min)$_r');
final _halfHour = RegExp(
  '$_l$_timeLead\\s+(?:en\\s+)?(?:halvtimme|halv\\s+timme)(?:n)?$_r',
);
final _hours = RegExp(
  '$_l$_timeLead\\s+(en|ett|två|tre|1|2|3)\\s+timm(?:e|ar)$_r',
);
final _quarter = RegExp('$_l$_timeLead\\s+(?:en\\s+)?kvart(?:en)?$_r');
final _timeVerb = RegExp(
  '$_l(?:som\\s+)?(?:går|tar|klaras)\\s+(?= *max \\d+ min)',
);

final _whoIsAllergic = RegExp(
  '$_l(?:jag|vi|han|hon|hen|dom|de)\\s+(?:är|blir)\\s+'
  '(?=[a-zåäö]*(?:allerg|intoleran|överkänslig|overkanslig)|celiaki)',
);
final _relativeIsAllergic = RegExp(
  '$_l(?:min|mitt|vår|vårt|mina|våra)\\s+'
  '(?:dotter|son|barn|man|fru|sambo|pojke|flicka|mamma|pappa|kille|tjej|bebis|syster|bror)'
  '\\s+(?:är\\s+|har\\s+)?(?=[a-zåäö]*(?:allerg|intoleran))',
);
final _weTolerate = RegExp(
  '$_l(?:vi|jag)\\s+(?=(?:tål|tal|klarar|slipper|undviker)\\s)',
);
final _weEatNot = RegExp(
  '$_l(?:(?:vi|jag)\\s+)?äter\\s+(?=(?:inte|ingen|inget|inga)$_r)',
);
final _inTheFamily = RegExp('$_l(?:i\\s+familjen|i\\s+hushållet)$_r');
final _thisWeek = RegExp(
  '$_l(?:(?:den\\s+här|denna|den|nästa)\\s+veckan?|(?:i|under)\\s+veckan)$_r',
);
final _thanks = RegExp('$_l(?:tack\\s+så\\s+mycket|tack)$_r');
// "fisk nej tack" says no after the food; read before "tack" goes.
// "nej tack till fisk" says no before the food and is left to the
// negation words.
final _refusedAfter = RegExp(
  '$_l([a-zåäö]+),?\\s+nej\\s+tack$_r(?!\\s+till$_r)',
);
final _canBeFrozen = RegExp(
  '$_l(?:något\\s+)?(?:som\\s+)?går\\s+att\\s+frysa$_r',
);
final _notTooSpicy = RegExp(
  '$_l(?:inte|ej)\\s+(?:så|för|alltför)\\s+stark(?:t|a)?$_r',
);
final _adjectiveFood = RegExp('$_l([a-zåäö]{3,})\\s+mat$_r');
final _fillerWords = RegExp(
  '$_l(?:mycket|något|nåt|någon|ännu\\s+mer|mer)$_r(?!\\s+än$_r)',
);
final _timesWord = RegExp(
  '$_l([a-zåäö]+)\\s+(\\d+|en|ett|två|tre|fyra|fem|sex|sju)\\s+(?:gånger|gång|ggr)$_r',
);
final _spaces = RegExp(r'\s+');

const _notAdjective = {
  'vilken',
  'ingen',
  'inte',
  'utan',
  'inga',
  'inget',
  'bra',
  'god',
  'gott',
};

String rewriteWishPhrasing(String input, Lexicon lexicon) {
  var s = RefusalRewrites.withoutOpinions(input, lexicon);
  s = RefusalRewrites.ourNoFirst(s, lexicon);

  s = s.replaceAllMapped(_minutes, (m) => ' max ${m.group(1)} min ');
  s = s.replaceAll(_halfHour, ' max 30 min ');
  s = s.replaceAllMapped(
    _hours,
    (m) => ' max ${_hourWords[m.group(1)]} min ',
  );
  s = s.replaceAll(_quarter, ' max 15 min ');
  s = s.replaceAll(_timeVerb, '');

  s = s.replaceAll(_whoIsAllergic, '');
  s = s.replaceAll(_relativeIsAllergic, '');
  s = s.replaceAll(_weTolerate, '');
  s = s.replaceAll(_weEatNot, '');
  s = s.replaceAll(_inTheFamily, ' ');
  s = s.replaceAll(_thisWeek, ' ');
  s = s.replaceAllMapped(_refusedAfter, (m) => ' utan ${m.group(1)} ');
  s = s.replaceAll(_thanks, ' ');
  s = s.replaceAll(_canBeFrozen, ' frysbart ');
  s = s.replaceAll(_notTooSpicy, ' milt ');

  s = s.replaceAllMapped(_adjectiveFood, (m) {
    final before = m.group(1)!;
    return _notAdjective.contains(before) ? m.group(0)! : before;
  });
  s = s.replaceAll(_fillerWords, ' ');
  s = _timesAsCount(s, lexicon);
  s = _moveCountInFront(s, lexicon);

  return s.replaceAll(_spaces, ' ').replaceAll(RegExp(r'\s+,'), ',').trim();
}

// "kyckling Y gånger" becomes a dish count. After a negation the phrase is
// left as written: the negation must stay in front of its food.
String _timesAsCount(String s, Lexicon lexicon) {
  final negationEnds = {
    for (final key in lexicon.of(LexiconCategory.negationWords).keys)
      key.split(' ').last,
  };
  final numbers = lexicon.of(LexiconCategory.numbers);
  final vocab = {
    ...lexicon.of(LexiconCategory.formatStems),
    ...lexicon.of(LexiconCategory.themeStems),
    ...lexicon.of(LexiconCategory.dietaryStems),
    ...lexicon.of(LexiconCategory.cuisineStems),
  };
  return s.replaceAllMapped(_timesWord, (m) {
    final what = m.group(1)!;
    if (!vocab.containsKey(what)) return m.group(0)!;
    final before = s.substring(0, m.start).trimRight().split(' ').last;
    if (negationEnds.contains(before)) return m.group(0)!;
    final word = m.group(2)!;
    final n = readWishNumber(word) ?? int.tryParse(numbers[word].orEmpty());
    if (n == null) return m.group(0)!;
    return '$n middagar $what';
  });
}

// "vegetariskt 4 middagar": the count belongs in front of the meal word, where
// the clause reader looks for it.
String _moveCountInFront(String s, Lexicon lexicon) {
  final meals = lexicon.of(LexiconCategory.mealStems).keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final numbers = lexicon.of(LexiconCategory.numbers).keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  if (meals.isEmpty) return s;
  final countAlt = ['\\d+', ...numbers.map(RegExp.escape)].join('|');
  final mealAlt = meals.map(RegExp.escape).join('|');
  final countedMeal = RegExp('$_l($countAlt)\\s+(?:$mealAlt)$_r');
  final leadingCount = RegExp('^(?:$countAlt)$_r');
  final parts = s.split(RegExp(r'(?<=[,;])'));
  return parts.map((part) {
    final trimmed = part.trimLeft();
    if (trimmed.contains('varav') || leadingCount.hasMatch(trimmed)) {
      return part;
    }
    final m = countedMeal.firstMatch(trimmed);
    if (m == null || m.start == 0) return part;
    final counted = m.group(0)!;
    final rest = trimmed.replaceRange(m.start, m.end, ' ');
    return ' $counted $rest';
  }).join();
}
