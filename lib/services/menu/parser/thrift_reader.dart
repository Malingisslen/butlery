/// Takes "Storsparvecka", "billigt", "snålt", "spara pengar" and the like out
/// of a wish when they are about the whole week (BUT-2542). Pure: no I/O.
///
/// A cheap word that is about some dishes only ("2 billiga och 3 snabba",
/// "något billigt", "billigt på måndag") stays for the parser, which reads it
/// from the lexicon beside the count, the meal and the day.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/count_reader.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';
import 'package:butlery/services/menu/parser/thrift_phrases.dart';

/// The recipe tag that says a dish is cheap (V-190), and the value the
/// lexicon gives every cheap word.
const cheapTag = 'budgetvänlig';

const _l = wordStart;
const _r = wordEnd;
const _ends = '(?=\\s*(?:\$|[,;])|\\s+(?:och|o|samt|men)$_r)';

/// "Laga extra och spara" is about leftovers, so "spara" alone counts only
/// where a part of the wish begins.
final _loneSave = RegExp(
  '(?<=^\\s*|[,;]\\s*)${thriftWant}spara(?:\\s+spara)*$_ends',
);

final _cheapWord = RegExp(
  '$_l$thriftDegree(billigaste|billigast|billigare|billiga|billigt|billig|'
  'budgetvänliga|budgetvänligt|budgetvänlig|budget|prisvärda|prisvärt|'
  'prisvärd|snålare|snåla|snålt|snål|sparsamma|sparsamt|sparsam|ekonomiska|'
  'ekonomiskt|ekonomisk|lågbudget|studentbudget|lågpris|'
  'plånboksvänliga|plånboksvänligt|plånboksvänlig)$_r'
  '(?:\\s+(?:mat|rätter|recept|maträtter)$_r)?',
);

/// "Snål på salt", "sparsam med grädden", "snåla inte" are about the cooking.
final _ofCooking = RegExp('^(?:snål|sparsam)');
final _aboutSome = RegExp('^\\s+(?:på|med|inte)$_r');

/// "Budgetmiddagar", "en sparrätt".
final _cheapDish = RegExp(
  '$_l(?:lågbudget|budget|storspar|spar)-?'
  '(middagar|middag|rätter|rätt|luncher|lunch|mat)$_r',
);

/// "Två av dem ska vara billiga" is "två billiga".
final _someOfThem = RegExp(
  '$_l(?:(?:bara|kan|exakt|precis|helst|gärna)\\s+)*'
  '(\\d+|en|ett|två|tre|fyra|fem|sex)'
  '(?:\\s+(?:av|dem|de|dessa|andra|lite|middagarna|rätterna|dagarna|som|ska|kan|får|behöver|måste|'
  'bör|gärna|vara|va|är|bli)$_r)+'
  '(?=\\s+(?:billig|budget|prisvärd|snål|plånboksvänlig))',
);

final _ofThem = RegExp('${_l}av$_r');

/// "Av sju middagar ska fyra ..." and "7 middagar men bara 3 billiga" both
/// say "varav".
final _ofSoMany = RegExp(
  '${_l}av\\s+([a-zåäö0-9]+\\s+(?:middagar|rätter|luncher))\\s+'
  '(?:ska|kan|får|behöver|måste|bör)(?=\\s)',
);
final _butSoMany = RegExp(
  '\\s+men(?=\\s+(?:\\d+|en|ett|två|tre|fyra|fem|sex)\\s+billig)',
);

final _partBreak = RegExp('[,;]|$_l(?:och|samt|plus|men|varav|där)$_r');
final _word = RegExp('[a-zåäö0-9]+');
final _notDishes = RegExp(
  '\\d+\\s*(?:minuter|minut|min|personer|pers|vuxna|barn)$_r|'
  '${_l}för\\s+(?:\\d+|två|tre|fyra|fem|sex|sju|åtta)$_r',
);

final _aboutHowMany = RegExp(
  r'^\s*(?:(?:minst|högst|max|ungefär|cirka|ca|typ|bara|kanske|gärna)\s+)+',
);

/// "Något billigt" asks for a dish, as "något vegetariskt" does (V-144).
const _oneDish = {'något', 'nåt', 'någon', 'nån', 'nagot', 'några', 'nagra'};

/// What may stand after a cheap word that is about the week, though the
/// lexicon has it as a kind of dish or meal.
const _goesOn = {'middagar', 'vardagsmiddagar', 'veckomeny', 'meny', 'mat'};

/// Where the lexicon keeps the words for what a dish is ("billig pasta").
const _dishWords = [
  LexiconCategory.formatStems,
  LexiconCategory.themeStems,
  LexiconCategory.cuisineStems,
  LexiconCategory.mealStems,
  LexiconCategory.verbObjectMap,
  LexiconCategory.allergenNounStems,
];

bool _saysWhichDish(String word, Lexicon lexicon) => _dishWords.any(
  (category) => lexicon
      .of(category)
      .keys
      .any((k) => k.length < 4 ? word == k : word.startsWith(k)),
);

/// [text] without what was read, and whether the whole week is to be cheap.
///
/// [singleDishWords] are the words the user put "något" before, which the
/// spoken-register pass has taken away by now. "Något billigare" compares and
/// asks for no dish of its own.
({String text, bool isCheapWeek}) readThrift(
  String text,
  Lexicon lexicon,
  List<TraceEntry> understood,
  Set<String> singleDishWords,
) {
  final isNo = refusalWordsOf(lexicon);
  var working = text
      .replaceAllMapped(_ofSoMany, (m) => '${m.group(1)} varav')
      .replaceAllMapped(_cheapDish, (m) {
        final dish = m.group(1)!;
        final isOne = const {'middag', 'rätt', 'lunch', 'mat'}.contains(dish);
        return '${isOne ? 'billig' : 'billiga'} $dish';
      })
      .replaceAllMapped(
        _someOfThem,
        (m) =>
            _ofThem.hasMatch(m.group(0)!) ? 'varav ${m.group(1)}' : m.group(1)!,
      )
      .replaceAll(_butSoMany, ' varav');
  var isCheap = false;

  void take(RegExpMatch m, {required bool cheap}) {
    isCheap = isCheap || cheap;
    understood.add(
      TraceEntry(label: m.group(0)!.trim(), category: TraceCategory.novelty),
    );
    working = withoutPhrase(working, m, '');
  }

  for (final phrase in thriftPhrases) {
    final re = RegExp('$_l${phrase.pattern}');
    var from = 0;
    while (from < working.length) {
      final m = re.allMatches(working, from).firstOrNull;
      if (m == null) break;
      if (mayTakePhrase(working, m, phrase.saysNo, isNo)) {
        take(m, cheap: phrase.isCheap);
        from = 0;
      } else {
        from = m.start + 1;
      }
    }
  }
  final saves = _loneSave.firstMatch(working);
  if (saves != null && mayTakePhrase(working, saves, false, isNo)) {
    take(saves, cheap: true);
  }

  var from = 0;
  while (from < working.length) {
    final m = _cheapWord.allMatches(working, from).firstOrNull;
    if (m == null) break;
    final word = m.group(1)!;
    if (_ofCooking.hasMatch(word) &&
        _aboutSome.hasMatch(working.substring(m.end))) {
      from = m.end;
      continue;
    }
    final said = _word.allMatches(m.group(0)!);
    final isOneDish =
        word != 'billigare' &&
        said.any((w) => singleDishWords.contains(w.group(0)));
    if (!isOneDish && _isAboutTheWeek(working, m, lexicon, isNo)) {
      take(m, cheap: true);
      from = 0;
      continue;
    }
    // The lexicon knows "billiga" and "billigt" only.
    final known = word.endsWith('a') ? 'billiga' : 'billigt';
    final asKnown = m.group(0)!.replaceFirst(word, known);
    working = working.replaceRange(m.start, m.end, asKnown);
    from = m.start + asKnown.length;
  }
  return (text: tidyWish(working), isCheapWeek: isCheap);
}

bool _isAboutTheWeek(
  String text,
  RegExpMatch m,
  Lexicon lexicon,
  bool Function(String) isNo,
) {
  final before = text.substring(0, m.start);
  final after = text.substring(m.end);
  final breaks = _partBreak.allMatches(before);
  final lead = breaks.isEmpty ? before : before.substring(breaks.last.end);
  final tail = after.substring(
    0,
    _partBreak.firstMatch(after)?.start ?? after.length,
  );
  final last = _word.allMatches(lead).lastOrNull?.group(0);
  if (last != null && _oneDish.contains(last)) return false;
  if (last != null && detectCount(last, lexicon).label != null) return false;

  if (!mayTakePhrase(text, m, false, isNo)) {
    // "Utan nötter billigt": the word is no food, so with nothing after it
    // the refusal keeps what it is about.
    final isRefused =
        last == null || isNo(last) || const {'vara', 'för'}.contains(last);
    if (isRefused || tail.trim().isNotEmpty) return false;
  }

  final part = '$lead $tail'
      .replaceAll(_notDishes, ' ')
      .replaceFirst(_aboutHowMany, '');
  if (detectCount(part, lexicon).label != null) return false;
  final days = lexicon.of(LexiconCategory.dayNames);
  if (_word.allMatches(part).any((w) => days.containsKey(w.group(0)))) {
    return false;
  }
  final next = _word.firstMatch(tail)?.group(0);
  return next == null ||
      _goesOn.contains(next) ||
      next.startsWith('snabb') ||
      dietLookup(next, lexicon) != null ||
      !_saysWhichDish(next, lexicon);
}
