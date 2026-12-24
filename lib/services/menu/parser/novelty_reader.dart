/// Takes what a wish says about cooked and uncooked dishes out of its text:
/// "säkra kort", "något nytt", "högst en ny", "favoriter", "senaste". Pure:
/// no I/O.
///
/// A phrase is only taken where removing it cannot move a no onto, or off, a
/// food: never next to a no, and after one in the same part of the wish only
/// when nothing follows it. Anything else is left for the parser as written.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/count_reader.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';

// Dart's \b is ASCII-only, so Swedish words are bounded by lookarounds.
const _l = r'(?<![a-zåäö0-9])';
const _r = r'(?![a-zåäö0-9])';

const _dish = r'(?:rätter|rätt|recept|maträtter|maträtt)';
const _meal = r'(?:middagar|middag|luncher|lunch|frukostar|frukost)';
const _cook = r'(?:lagat|gjort|testat|provat|prövat|ätit|smakat)';
const _new =
    r'(?:nyheter|nyhet|ny|nya|nytt|oprövade|oprövat|oprövad|otestade|otestat|'
    r'otestad|okända|okänd)';
const _before = r'(?:förut|tidigare|innan|förr)';
const _who = r'(?:som\s+)?(?:(?:vi|jag)\s+)?';
const _things = '(?:(?:$_dish|mat|sånt|sådant|det|de)\\s+)?';

/// What may follow "nytt" for it to mean a new dish and not "nytt år".
const _nyttEnds =
    r'(?=\s*(?:$|[,;])|\s+(?:och|samt|men|med|varje|per|på|i|till|den|som|'
    r'gärna|helst|utan)(?![a-zåäö0-9]))';

enum _Kind {
  safe,
  countedSafe,
  atMost,
  atLeast,
  countedNew,
  countedNewMeal,
  onlyNew,
  someNew,
  favourites,
  recent,
}

class _Phrase {
  _Phrase(this.kind, String pattern, {this.saysNo = false})
    : _pattern = pattern;

  final _Kind kind;
  final String _pattern;

  /// The phrase holds a no itself ("inget nytt").
  final bool saysNo;

  RegExp build(String number) =>
      RegExp('$_l(?:${_pattern.replaceAll('#', '($number)')})');
}

/// In order: a longer phrase before the shorter one it holds.
final _phrases = [
  _Phrase(
    _Kind.countedNew,
    '#\\s+(?:$_dish\\s+)?$_who(?:har\\s+)?(?:aldrig|inte)\\s+(?:har\\s+)?$_cook'
    '(?:\\s+(?:$_before|än))?$_r',
    saysNo: true,
  ),
  _Phrase(
    _Kind.onlyNew,
    '$_things$_who(?:har\\s+)?(?:aldrig|inte)\\s+(?:har\\s+)?$_cook'
    '(?:\\s+(?:$_before|än))?$_r',
    saysNo: true,
  ),
  _Phrase(
    _Kind.safe,
    '(?:inget\\s+nytt|inga\\s+nya(?:\\s+$_dish)?|inga\\s+nyheter|'
    'inga\\s+(?:nya\\s+)?(?:experiment|påhitt))$_r',
    saysNo: true,
  ),
  _Phrase(
    _Kind.atMost,
    '(?:högst|max|som\\s+mest)\\s+#\\s+$_new'
    '(?:\\s+(?:$_dish|$_meal))?$_r',
  ),
  _Phrase(
    _Kind.atMost,
    'inte\\s+(?:mer|fler)\\s+än\\s+#\\s+$_new(?:\\s+(?:$_dish|$_meal))?$_r',
    saysNo: true,
  ),
  _Phrase(
    _Kind.atLeast,
    '(?:minst|åtminstone)\\s+#\\s+$_new'
    '(?:\\s+(?:$_dish|$_meal))?$_r',
  ),
  _Phrase(_Kind.countedNewMeal, '#\\s+(?:ny|nya)\\s+($_meal)$_r'),
  _Phrase(_Kind.countedNew, '#\\s+$_new\\s+$_dish$_r'),
  _Phrase(
    _Kind.countedNew,
    '#\\s+(?:nya|ny|oprövade|otestade|okända)(?=\\s*(?:\$|[,;])|\\s+(?:och|o|å|samt|men)$_r)',
  ),
  _Phrase(_Kind.countedSafe, '#\\s+(?:säkra\\s+kort|säkert\\s+kort)$_r'),
  _Phrase(
    _Kind.safe,
    '(?:(?:säkra|trygga)\\s+kort|säkert\\s+kort|(?:det|de)\\s+vanliga|'
    '(?:beprövade|beprövat|beprövad|gamla\\s+(?:vanliga|säkra|godingar))(?:\\s+$_dish|\\s+kort)?)$_r',
  ),
  _Phrase(_Kind.safe, '(?:trygga|säkra|välkända|välbekanta)\\s+$_dish$_r'),
  _Phrase(
    _Kind.safe,
    'det\\s+(?:säkra|vi\\s+kan)(?=\\s*(?:\$|[,;])|\\s+(?:och|men|utan)$_r)',
  ),
  _Phrase(
    _Kind.safe,
    '$_things(?:som\\s+)?(?:vi|jag)\\s+(?:har\\s+)?redan\\s+(?:har\\s+)?'
    '$_cook(?:\\s+$_before)?$_r',
  ),
  _Phrase(
    _Kind.safe,
    '$_things$_who(?:har\\s+)?$_cook\\s+$_before$_r',
  ),
  _Phrase(
    _Kind.safe,
    '$_things$_who'
    'brukar\\s+(?:laga|äta|göra)$_r',
  ),
  _Phrase(
    _Kind.onlyNew,
    '(?:(?:bara|endast|enbart)\\s+$_new(?:\\s+$_dish)?|'
    'nya\\s+(?:rätter|recept|maträtter))$_r',
  ),
  _Phrase(
    _Kind.someNew,
    '(?:(?:testa|prova|pröva|laga)\\s+)?(?:nytt$_nyttEnds|'
    '(?:nytt\\s+recept|ny\\s+rätt|ny\\s+maträtt)$_r)',
  ),
  _Phrase(
    _Kind.favourites,
    '(?:#\\s+)?(?:(?:våra|mina|barnens|familjens|gamla)\\s+)*'
    '(?:favoriter(?:na)?|favvisar(?:na)?|favvo(?:rätter|recept)|'
    'favoritrecept(?:en)?|favoriträtt(?:er)?(?:na)?|älskling(?:ar|srätter|srätt|srecept)|'
    'hjärtade\\s+$_dish|favou?rites)$_r',
  ),
  _Phrase(
    _Kind.favourites,
    '$_things(?:som\\s+)?(?:vi|familjen|alla)\\s+'
    'älskar(?=\\s*(?:\$|[,;])|\\s+(?:och|men|utan)$_r)',
  ),
  _Phrase(
    _Kind.recent,
    '$_things$_who(?:har\\s+)?$_cook\\s+(?:nyligen|nyss|på\\s+sistone)$_r',
  ),
  _Phrase(
    _Kind.recent,
    '(?:(?:de|det)\\s+)?$_who(?:$_cook\\s+)?(?:på\\s+)?(?:den\\s+|de\\s+)?'
    '(?:senaste(?:\\s+(?:rätterna|recepten|tiden|månaden|veckorna))?|'
    'recent(?:ly)?(?:\\s+cooked)?)$_r(?!(?:\\s+\\S+)?\\s+(?:har|åt|hade)$_r)',
  ),
];

final _segmentBreak = RegExp('[,;]|${_l}men$_r');
final _joiner = RegExp('$_l(?:och|o|å|samt|plus|men|med)\\s+\$');
final _lead = RegExp(
  '$_l(?:(?:och|o|å|samt|plus|med|gärna|helst|mest|bara|endast|varav|några|lite)'
  '\\s+)+\$',
);
final _andNext = RegExp('^\\s*(?:och|o|å|samt|men)\\s+');
final _wordRe = RegExp(r'[a-zåäö0-9]+');
final _minutes = RegExp(r'\d+\s*min(?:uter)?');

/// "Inget nytt och nötfritt", "inget nytt utan nötter": what follows is a
/// refusal of its own, which the no before it does not turn around.
final _ownRefusal = RegExp(
  '^\\s*(?:(?:och|samt|plus|med|gärna|helst|eller)\\s+)*'
  '(?:utan$_r|[a-zåäö]+-?(?:fri|fritt|fria)$_r)',
);

const _nos = {
  'inte', 'ej', 'icke', 'aldrig', 'ingen', 'inget', 'inga', 'utan', 'nej', //
  'varken', 'slipp', 'slippa', 'slipper', 'skippa', 'undvik', 'undviker',
  'undvika', 'hoppa', 'utom', 'förutom', 'exklusive', 'minus', 'eller', 'än',
  'hatar', 'ogillar', 'trött', 'trötta', 'less', 'tål', 'bort',
};

/// [text] without the phrases read, and what they ask for.
({String text, NoveltyWish wish}) readNovelty(
  String text,
  Lexicon lexicon,
  List<TraceEntry> understood,
) {
  final numbers = lexicon.of(LexiconCategory.numbers);
  final words = numbers.keys.map(RegExp.escape).toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final number = ['\\d+', ...words].join('|');
  bool isNo(String word) =>
      _nos.contains(word) ||
      lexicon.of(LexiconCategory.negationWords).containsKey(word);

  var working = text;
  var minFresh = 0;
  int? maxFresh;
  int? safeCount;
  var countedNew = 0;
  var countedFavourites = 0;
  var safeOnly = false;
  var preferFresh = false;
  var favourites = false;
  var recentCooked = false;

  for (final phrase in _phrases) {
    final re = phrase.build(number);
    var from = 0;
    while (from < working.length) {
      final m = re.allMatches(working, from).firstOrNull;
      if (m == null) break;
      if (m.end == m.start || !_mayTake(working, m, phrase.saysNo, isNo)) {
        from = m.start + 1;
        continue;
      }
      final said = m.groupCount > 0 ? m.group(1) : null;
      final n = said == null
          ? 0
          : readWishNumber(said) ?? int.tryParse(numbers[said].orEmpty()) ?? 0;
      var stands = '';
      switch (phrase.kind) {
        case _Kind.safe:
          safeOnly = true;
        case _Kind.countedSafe:
          safeOnly = true;
          safeCount = (safeCount ?? 0) + n;
          stands = _countMark;
        case _Kind.atMost:
          maxFresh = n;
        case _Kind.atLeast:
          minFresh += n;
        case _Kind.countedNewMeal:
          countedNew += n;
          stands = '$n ${m.group(2)}';
        case _Kind.countedNew:
          countedNew += n;
          // "En ny rätt" is one dish in a week, not a week of one dish.
          if (n > 1) stands = _countMark;
        case _Kind.onlyNew:
          preferFresh = true;
        case _Kind.someNew:
          if (minFresh == 0) minFresh = 1;
        case _Kind.favourites:
          favourites = true;
          countedFavourites += n;
          if (n > 1) stands = _countMark;
        case _Kind.recent:
          recentCooked = true;
      }
      understood.add(
        TraceEntry(label: m.group(0)!.trim(), category: TraceCategory.novelty),
      );
      working = _without(working, m, stands);
      from = 0;
    }
  }

  final counted =
      (safeCount ?? 0) +
      (countedNew > 1 ? countedNew : 0) +
      (countedFavourites > 1 ? countedFavourites : 0);
  final settled = _settleCount(working, counted, lexicon);
  if (countedNew > 0) {
    minFresh += countedNew;
    maxFresh ??= minFresh;
  }
  return (
    text: settled.text,
    wish: NoveltyWish(
      minFresh: minFresh,
      maxFresh: maxFresh,
      safeOnly: safeOnly,
      safeCount: settled.placed || !safeOnly ? null : safeCount,
      preferFresh: preferFresh,
      favourites: favourites,
      recentCooked: recentCooked,
    ),
  );
}

/// Stands where a counted phrase stood until it is known whether the wish
/// counts its dishes elsewhere. No wish holds it: normalizing never writes it.
const _countMark = '\u0001';

bool _mayTake(
  String text,
  RegExpMatch m,
  bool saysNo,
  bool Function(String) isNo,
) {
  final before = text.substring(0, m.start);
  final after = text.substring(m.end);
  final next = _segmentBreak.firstMatch(after);
  final rest = after.substring(0, next?.start ?? after.length);
  final endsHere = rest.trim().isEmpty;
  if (saysNo && !endsHere && !_ownRefusal.hasMatch(rest)) return false;
  final nextWord = _wordRe.firstMatch(rest)?.group(0);
  if (nextWord != null && isNo(nextWord) && !_ownRefusal.hasMatch(rest)) {
    return false;
  }

  final breaks = _segmentBreak.allMatches(before);
  final segment = breaks.isEmpty ? before : before.substring(breaks.last.end);
  final saysNoBefore = _wordRe
      .allMatches(segment)
      .any((w) => isNo(w.group(0)!));
  if (!saysNoBefore) return true;
  final joiner = _joiner.firstMatch(segment);
  if (joiner == null || !endsHere) return false;
  final last = _wordRe
      .allMatches(segment.substring(0, joiner.start))
      .lastOrNull;
  return last != null && !isNo(last.group(0)!);
}

/// [text] with [stands] in place of the phrase and of the words that led to
/// it ("med", "gärna", "och"). A lead that another wish shares stays with
/// that one: "gärna säkra kort och kyckling" is still "gärna kyckling".
String _without(String text, RegExpMatch m, String stands) {
  final before = text.substring(0, m.start);
  final after = text.substring(m.end);
  if (stands.isNotEmpty) return '$before$stands$after';
  final lead = _lead.firstMatch(before)?.group(0);
  final and = _andNext.firstMatch(after);
  if (and != null && (lead != null || before.trim().isEmpty)) {
    return '$before${after.substring(and.end)}';
  }
  final kept = lead == null
      ? before
      : before.substring(0, before.length - lead.length);
  return '$kept $after';
}

/// "5 säkra kort" asks for five middagar when the wish counts no dishes
/// itself; in "5 middagar varav 3 säkra kort" it is about three of the five.
({String text, bool placed}) _settleCount(
  String text,
  int counted,
  Lexicon lexicon,
) {
  final bare = text.replaceAll(_markAndLead, ' ');
  final hasTotal =
      detectCount(bare.replaceAll(_minutes, ' '), lexicon).label != null &&
      (!_otherMeal.hasMatch(bare) || bare.contains('middag'));
  if (hasTotal || !text.contains(_countMark)) {
    return (text: _tidy(bare), placed: false);
  }
  final at = text.indexOf(_countMark);
  final rest = text.substring(at + 1).replaceAll(_markAndLead, ' ');
  return (
    text: _tidy('${text.substring(0, at)}$counted middagar$rest'),
    placed: true,
  );
}

final _markAndLead = RegExp(
  '(?:$_l(?:och|o|å|samt|plus|varav|med|gärna|helst)\\s+)*$_countMark',
);

/// "2 luncher och 3 säkra kort" says nothing of how many middagar.
final _otherMeal = RegExp('$_l(?:lunch|luncher|frukost|frukostar)$_r');
final _spaces = RegExp(r'\s+');

String _tidy(String text) =>
    text.replaceAll(_spaces, ' ').replaceAll(' ,', ',').trim();
