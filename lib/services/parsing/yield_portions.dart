import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe_unified.dart';

/// What a recipe's yield text states: servings ("4 portioner") or what the
/// recipe makes ("20 bullar"). At most one of the two is set.
typedef RecipeYield = ({int? portions, String? makes});

/// Reads a yield field: a number, a text, or the list some sites publish.
///
/// A number with no word after it is servings. In a list servings win over what
/// the recipe makes, but a bare number that only repeats that count is not
/// servings: `["20", "20 bullar"]` is 20 buns.
RecipeYield readYield(Object? yield_, {int max = 1000}) {
  final readings = [
    for (final item in yield_ is List ? yield_ : [yield_]) _read(item, max),
  ];
  for (final r in readings) {
    if (r.stated) return (portions: r.portions, makes: null);
  }
  final makes = readings.map((r) => r.makes).nonNulls.firstOrNull;
  for (final r in readings) {
    final portions = portionsBesideYield(r.portions, makes);
    if (portions != null) return (portions: portions, makes: null);
  }
  return (portions: null, makes: makes);
}

typedef _Reading = ({int? portions, bool stated, String? makes});

const _Reading _unread = (portions: null, stated: false, makes: null);

_Reading _read(Object? value, int max) {
  int? within(int? n) => n != null && n > 0 && n <= max ? n : null;
  _Reading servings(int? n, {bool stated = false}) {
    final portions = within(n);
    return (
      portions: portions,
      stated: stated && portions != null,
      makes: null,
    );
  }

  if (value == null) return _unread;
  if (value is num) return servings(value.toInt());

  final whole = value.toString().replaceAll(RegExp(r'[\s\u00a0]+'), ' ').trim();
  final served = _servings.firstMatch(whole);
  if (served != null) {
    return servings(int.tryParse(served.group(1)!), stated: true);
  }

  var text = whole;
  while (_label.hasMatch(text)) {
    text = text.replaceFirst(_label, '');
  }
  final count = _count.firstMatch(text);
  if (count == null) return _unread;
  final first = int.tryParse(
    (RegExp(r'\d+').firstMatch(count.group(0)!)?.group(0)).toString(),
  );
  final word = _word.firstMatch(text.substring(count.end))?.group(1);
  if (word == null || _joiners.contains(word.toLowerCase())) {
    return servings(first);
  }
  if (_otherCounts.hasMatch(word) || first == 0) return _unread;
  return (portions: null, stated: false, makes: _bounded(text));
}

String? _bounded(String text) {
  String trimmed(String s) => s.replaceFirst(RegExp(r'[\s.,;:!]+$'), '');
  var makes = trimmed(text);
  if (makes.length > RecipeCore.maxYieldLength) {
    makes = trimmed(makes.split(RegExp(r'\s*(?:[(;]|[.,](?!\d))')).first);
  }
  return makes.isEmpty || makes.length > RecipeCore.maxYieldLength
      ? null
      : makes;
}

/// [portions], or null when it is the count in [makes] read as servings.
int? portionsBesideYield(int? portions, String? makes) =>
    portions != null && portions == _leadingCount(makes) ? null : portions;

int? _leadingCount(String? makes) => makes == null
    ? null
    : int.tryParse(
        RegExp(r'^\s*(\d+)(?![\d.,/]*\d)').firstMatch(makes)?.group(1) ?? '-',
      );

const _dash = r'(?:[-–—]|till|to|eller|or)';
const _amount = r'(?:\d+(?:[.,]\d+)?(?:\s?\d*/\d+)?\s?[½¼¾⅓⅔]?|[½¼¾⅓⅔])';
const _end = r'(?![a-zåäö])';

final _count = RegExp(
  '$_amount(?:\\s*$_dash\\s*$_amount)?',
  caseSensitive: false,
);

/// The word right after a count; a parenthesis or a comma ends the count.
final _word = RegExp(r'^\s*([a-zåäöéü]+)', caseSensitive: false);

final _servings = RegExp(
  '(\\d+)(?:\\s*$_dash\\s*\\d+)?\\s*(?:[a-zåäöé]+\\s+)?'
  '(?:[a-zåäöé]*portion[a-zåäö]*|port$_end|p$_end|pers(?:on[a-z]*)?$_end|'
  'servings?$_end|people$_end|adults?$_end|vuxna$_end|barn$_end|'
  'gäster$_end|guests$_end|pax$_end|porsjon[a-z]*|porci[a-zó]+|annos[a-zä]*)',
  caseSensitive: false,
);

const _about = r'(?:ca\.?|cirka|c:a|ungefär|omkring|about|approx\.?|around)';

final _label = RegExp(
  '^(?:(?:antal(?:\\s+portioner)?|portioner|portion|ger|räcker\\s+till|för|'
  'makes|yields?|servings?|serves|receptet|satsen)(?:\\s*:\\s*|\\s+)|'
  '$_about\\s+)',
  caseSensitive: false,
);

/// Words after a count that name nothing: "4 som förrätt", "4 to share".
const _joiners = {
  'som', 'och', 'eller', 'till', 'beroende', 'med', 'per', 'x', //
  'as', 'and', 'or', 'to', 'depending', 'with', 'if', 'for',
};

/// Counts that are neither servings nor something the recipe makes.
final _otherCounts = RegExp(
  '^(?:min(?:ut(?:er)?|utes?|s)?|tim(?:mar|me)?|h|hours?|dag(?:ar)?|days?|'
  'veck(?:a|or)|weeks?|år|years?|grader|kcal|kalorier|calories|kj|procent|'
  'percent|protein|kolhydrater|carbs)$_end',
  caseSensitive: false,
);

/// Why a tier's servings are only medium sure: the text says them outright.
const kPortionsSaidInText = 'Extracted from text';

/// The servings a free text states ("4 portioner", "för 6 personer"), or null
/// when it states none. "4-5 portioner" reads as the range's lower bound.
int? portionsInText(String text) {
  final lower = text.toLowerCase();
  for (final line in lower.split('\n')) {
    final heading = _servingsHeading.firstMatch(line.trim());
    if (heading != null) return int.tryParse(heading.group(1)!);
  }
  for (final pattern in _statedPortions) {
    final match = pattern.firstMatch(lower);
    if (match != null && !_countsThings(match, text)) {
      return int.tryParse(match.group(1)!);
    }
  }
  return null;
}

/// [portionsInText] from the first short line in [lines] that says so ("Portioner: 8",
/// "Det här behöver du till 4 portioner:"). A long line is a story, and "vi var
/// 2 personer" in it is not the recipe's yield. "Den räcker till 3 – 4
/// portioner" in one is.
int? portionsOnOwnLine(Iterable<String> lines) =>
    lines
        .where((line) => line.length <= 50)
        .map(portionsInText)
        .nonNulls
        .firstOrNull ??
    lines
        .map((line) => int.tryParse((_lastsFor.firstMatch(line)?[1]).orEmpty()))
        .nonNulls
        .firstOrNull;

final _lastsFor = RegExp(
  '(?:^|\\s)(?:den|det|detta|receptet|satsen|rätten|grytan|soppan)\\s+räcker\\s+'
  '(?:gott\\s+)?(?:till|för|åt)\\s+(?:(?:ca\\.?|cirka|ungefär)\\s+)?$_range\\s*'
  '(?:portion|person)',
  caseSensitive: false,
);

/// "Portioner: 20 små bullar" names what is made after the number. Only when
/// it ends the line and is in lower case: "Portioner: 4 Tid: 30 min" and
/// "Portioner: 4 Skriv ut" are servings beside a page's own words.
bool _countsThings(RegExpMatch match, String text) {
  if (!_portionsLabel.hasMatch(match.group(0)!)) return false;
  final after = _madeAfterNumber.firstMatch(
    text.substring(match.end).split('\n').first,
  );
  if (after == null) return false;
  final first = after.group(1)!;
  return !_joiners.contains(first) &&
      !_servings.hasMatch('1 ${after.group(0)!.trim()}') &&
      (after.group(2) != null || !_sizes.contains(first));
}

final _portionsLabel = RegExp(r'^(?:portioner?|servings?|yields?)\s*:');
final _madeAfterNumber = RegExp(
  r'^\s*([a-zåäöé-]{3,})(?:\s+([a-zåäöé-]{2,}))?[\s.]*$',
);
const _sizes = {
  'stora', 'små', 'normala', 'rejäla', 'generösa', 'cirka', //
  'lagom', 'totalt', 'ungefär', 'hungriga',
  'huvudrätter', 'förrätter', 'efterrätter', 'middagar', 'luncher',
};

/// Whether [line] is how some cookbooks open the ingredient list, saying who
/// it feeds or what it makes: "För 4 behövs:", "Till soppa för 4-5:", "Till 6
/// bröd:".
bool isYieldHeading(String line) {
  final lower = line.trim().toLowerCase();
  return _servingsHeading.hasMatch(lower) || _makesHeading.hasMatch(lower);
}

/// What a free text says the recipe makes ("Ger 20 bullar", "Antal: 26 st"),
/// or null when it says nothing or states servings.
///
/// Only said outright, or on a line of its own above the ingredients: "2
/// bullar" further down is an ingredient.
String? makesInText(String text) => _makesIn(text).makes;

/// [text] without the lines above the ingredients that only say what the
/// recipe makes, so none is read as the title or an ingredient.
String withoutMakesLines(String text) {
  final (:makes, :countLine) = _makesIn(text);
  if (makes == null) return text;
  final lines = text.split('\n');
  final heading = lines.indexWhere(_ingredientHeading.hasMatch);
  return [
    for (var i = 0; i < lines.length; i++)
      if (i != countLine && (i >= heading || !isYieldLine(lines[i]))) lines[i],
  ].join('\n');
}

/// What [text] says the recipe makes, and the line it stood on when that line
/// was only a count.
({String? makes, int? countLine}) _makesIn(String text) {
  if (portionsInText(text) != null) return (makes: null, countLine: null);
  final lines = [for (final l in text.split('\n')) l.trim()];
  for (final line in lines) {
    final makes = _saidMakes(line);
    if (makes != null) return (makes: makes, countLine: null);
  }
  final note = _countNoteOver(lines);
  if (note != null) return (makes: readYield(note).makes, countLine: null);
  final at = _countLineAt(lines);
  return at == null
      ? (makes: null, countLine: null)
      : (makes: readYield(lines[at]).makes, countLine: at);
}

/// "(ca 12 pannkakor)" right above an amount. Below one it may say how much
/// that row is.
String? _countNoteOver(List<String> lines) {
  final filled = [
    for (final line in lines)
      if (line.isNotEmpty) line,
  ];
  for (var i = 1; i < filled.length - 1; i++) {
    final note = _countNote.firstMatch(filled[i])?.group(1);
    if (note != null &&
        _countLine.hasMatch(note) &&
        _opensWithAmount.hasMatch(filled[i + 1]) &&
        !_amountOfSomething.hasMatch(filled[i - 1])) {
      return note;
    }
  }
  return null;
}

final _amountOfSomething = RegExp(
  '^\\W*(?:$_about\\s*)?$_amount\\s*[a-zåäöéü]',
  caseSensitive: false,
);

final _countNote = RegExp(r'^\(([^()]{4,60})\)$');

/// The line above the ingredient heading that is only a count of baked goods.
/// Beside other lines that open with an amount it may be an ingredient, and a
/// dropped one hides an allergen.
int? _countLineAt(List<String> lines) {
  final heading = lines.indexWhere(_ingredientHeading.hasMatch);
  if (heading < 0) return _bareCountAt(lines);
  final amounts = [
    for (var i = 0; i < heading; i++)
      if (_opensWithAmount.hasMatch(lines[i]) && !_timeLine.hasMatch(lines[i]))
        i,
  ];
  return amounts.length == 1 && _countLine.hasMatch(lines[amounts.single])
      ? amounts.single
      : null;
}

/// Whether line [i] is "4 stycken" and the next line does not say of what.
bool isCountOfNothing(List<String> lines, int i) {
  if (!_bareCount.hasMatch(lines[i].trim())) return false;
  final next = lines
      .skip(i + 1)
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .firstOrNull;
  return next == null || _opensWithAmount.hasMatch(next);
}

/// "25-30 st" over a list without a heading. A count that names nothing is no
/// ingredient, unless the next line says what is counted.
int? _bareCountAt(List<String> lines) {
  final at = lines.indexWhere(_opensWithAmount.hasMatch);
  if (at < 0 || !isCountOfNothing(lines, at)) return null;
  return lines.skip(at + 1).any((l) => l.trim().isNotEmpty) ? at : null;
}

/// Whether the whole of [line] says what the recipe makes, so it is neither a
/// title, an ingredient nor a step.
bool isYieldLine(String line) {
  if (isYieldHeading(line)) return true;
  final said = _said.firstMatch(line.trim());
  return said != null &&
      _saidMakes(line) != null &&
      said.start == 0 &&
      RegExp(r'^[\s.!]*$').hasMatch(line.trim().substring(said.end));
}

String? _saidMakes(String line) {
  if (_nutrition.hasMatch(line)) return null;
  final heading = _makesHeading.firstMatch(line.trim());
  if (heading != null) return readYield(heading.group(1)).makes;
  for (final said in _said.allMatches(line)) {
    final count = said.group(1)!;
    final first = said.group(2)!;
    final second = said.group(3);
    final both =
        second != null &&
        !_joiners.contains(second.toLowerCase()) &&
        !_stops.contains(second.toLowerCase()) &&
        !_madeThing.hasMatch(first);
    final makes = readYield(
      both ? '$count $first $second' : '$count $first',
    ).makes;
    if (makes != null) return makes;
  }
  return null;
}

const _letters = r'[a-zåäöéü]+(?:-[a-zåäöéü]+)*';

final _said = RegExp(
  r'(?:^|(?<=[.!?;,(•*]\s?))\s*(?:(?:receptet|satsen|degen|recipe|this)\s+)?'
  r'(?:(?:ger|räcker\s+till|makes|yields?)(?:\s*:\s*|\s+)|'
  r'(?:antal(?:\s+portioner)?|portioner|servings?)\s*:\s*)'
  '(?:$_about\\s*)?'
  '($_amount(?:\\s*$_dash\\s*$_amount)?)\\s*($_letters)(?:\\s+($_letters))?',
  caseSensitive: false,
);

/// Where a phrase that names what is made has ended.
const _stops = {
  'på', 'i', 'av', 'så', 'om', 'när', 'att', 'det', 'du', 'which', 'that', //
  'in', 'of', 'so', 'when', 'you', 'the', 'it',
};

final _nutrition = RegExp(
  r'kcal|kalori|calorie|protein|kolhydrat|carbs|energi|\bkj\b',
  caseSensitive: false,
);

/// Things a recipe is counted in. Only used where a wrong word would cost: a
/// count said outright takes any word.
const _things =
    'st|styck(?:en)?|bitar|pcs|pieces|[a-zåäö]*(?:bullar|kakor|bröd|limpor|'
    'frallor|muffins|cupcakes|cookies|scones|våfflor|pannkakor|plättar|'
    'bollar|rutor|semlor|kex|bars|buns|rolls|brownies|kladdkaka|tårta|'
    'långpanna|burkar|flaskor|glas)';

final _madeThing = RegExp('^(?:$_things)\$', caseSensitive: false);

/// Narrower than [_things]: what is as often bought as baked ("4
/// hamburgerbröd", "200 g digestivekex", "20 köttbullar") stays an ingredient.
final _countLine = RegExp(
  '^(?:$_about\\s*)?\\d+(?:\\s*[-–]\\s*\\d+)?\\s*'
  '(?:(?!(?:$_measures)$_end)$_letters\\s+)?'
  '(?:st|styck(?:en)?|bitar|pcs|pieces|(?!kött|fisk|ris|majs)[a-zåäö]*(?:bullar|'
  'kakor|muffins|cupcakes|cookies|scones|bollar|rutor|semlor|buns|brownies))'
  '\\.?\$',
  caseSensitive: false,
);

final _bareCount = RegExp(
  '^(?:$_about\\s*)?\\d+(?:\\s*[-–]\\s*\\d+)?\\s*(?:st|styck(?:en)?)\\.?\$',
  caseSensitive: false,
);

const _measures =
    'g|gram|kg|hg|mg|l|liter|dl|cl|ml|msk|tsk|krm|kopp(?:ar)?|cups?|tbsp|tsp|'
    'oz|lb|burk(?:ar)?|paket|pkt|förp(?:ackning(?:ar)?)?|påsar?|ask(?:ar)?|'
    'rullar?';

final _opensWithAmount = RegExp(
  '^\\W*(?:$_about\\s*)?$_amount',
  caseSensitive: false,
);
final _timeLine = RegExp(
  '^\\W*(?:$_about\\s*)?$_amount(?:\\s*$_dash\\s*$_amount)?\\s*'
  '(?:min(?:uter|utes?|s)?|tim(?:mar|me)?|h|hours?)$_end',
  caseSensitive: false,
);

final _ingredientHeading = RegExp(
  r'^\W*(?:ingredienser|ingredients|du behöver)\W*$',
  caseSensitive: false,
);

const _range = r'(\d+)(?:\s*[-–]\s*\d+)?';

const _needs =
    r'(?:behövs|behöver\s+(?:du|man)|kan\s+(?:du|man)\s+ta|tar\s+(?:du|man)|'
    r'åtgår|går\s+det\s+åt)';

/// The words or the colon are what tell it from a shop offer ("betala för 2").
final _servingsHeading = RegExp(
  '^(?:(?:(?:det\\s+här|detta)\\s+behövs|till\\s+[a-zåäö]+|[a-zåäö]+)\\s+'
  '(?=för))?(?:för|till)\\s+(\\d{1,2})(?:\\s*[-–]\\s*\\d{1,2})?'
  '(?:\\s+(?:hungriga|personer|portioner|pers))?'
  '(?:\\s*$_needs\\s*:?|\\s*:|(?<=(?:behövs|ingredienser)\\s+för\\s+[\\d\\s–-]+))\$',
);

final _makesHeading = RegExp(
  '^(?:till|för)\\s+(\\d{1,3}(?:\\s*[-–]\\s*\\d{1,3})?\\s+(?:$_letters\\s+)?(?:$_things))'
  '(?:\\s*$_needs\\s*:?|\\s*:)\$',
  caseSensitive: false,
);
// "2 persiljekvistar" is an ingredient, not two servings.
const _persons = r'pers(?:on(?:er)?|\.)?(?![a-zåäö])';
// "Portioner: 26 st" counts pieces, "Portioner: 5 dl" an amount.
const _notThings =
    '(?!\\d)(?!\\s*[-–]\\s*\\d)'
    '(?!\\s*(?:$_things|dl|cl|ml|l|liter|g|gram|kg|hg)$_end)';
final _statedPortions = [
  RegExp('portioner?\\s*:\\s*$_range$_notThings'),
  RegExp('servings?\\s*:\\s*$_range$_notThings'),
  RegExp(
    '(?:^|[^a-zåäö])yields?\\s*:\\s*(?:$_about\\s+)?$_range\\s*'
    '(?:(?:to|-)\\s*\\d+\\s*)?servings?(?![a-zåäö])',
  ),
  RegExp(
    '(?:^|[^a-zåäö])serves\\s*:?\\s*(?:$_about\\s+)?$_range$_notThings',
  ),
  RegExp('$_range\\s*(?:(?:to|-)\\s*\\d+\\s*)?servings?(?![a-zåäö])'),
  RegExp('$_range\\s*port(?:ion[a-zåäö]*)?(?![a-zåäö])'),
  // A unit after the number, so a shop offer ("betala för 2") is not a yield.
  RegExp('för\\s*$_range\\s*(?:$_persons|port)'),
  RegExp('$_range\\s*$_persons'),
];
