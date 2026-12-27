/// Where the sentences of a wish end, for the readers of how many eat. The
/// rest of the parser reads the wish without its full stops, so "för 8. soy
/// free" would count the soy and not the guests (BUT-2767). Pure: no I/O.
library;

import 'dart:math';

/// Stands after the last word of a sentence.
const sentenceEnd = '.';

/// Joins the two halves of a decimal number: "3.5" is no number of guests.
const decimalPoint = '·';

final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);
final _digits = RegExp(r'^\d+$');
final _endMark = RegExp(r'[!?\n]|\.');

/// A full stop after these only shortens the word.
const _shortened = {
  'ca', 'c', 'kl', 'ev', 'inkl', 'exkl', 'nr', 'obs', 'resp', 'max', 'min', //
  'mån', 'tis', 'ons', 'tor', 'tors', 'fre', 'lör', 'sön',
  't', 'ex', 'bl', 'a', 'd', 'v', 's', 'dvs', 'osv', 'mm', 'm', 'fl',
};

/// "8 pers. på lördag" goes on, "8 pers. tacos" does not.
const _shortPeople = {'pers', 'st', 'port'};
const _goesOn = {'på', 'i', 'till'};

/// No sentence ends after one of these, whatever sign or line break follows.
const _leadsOn = {
  'på', 'i', 'till', 'för', 'med', 'utan', 'och', 'eller', 'vi', 'är', //
  'blir', 'en', 'ett', 'om', 'av',
};

/// Nor before one of these: "3 vuxna\noch 2\nbarn".
const _ledTo = {
  'vuxna', 'barn', 'personer', 'pers', 'st', 'stycken', 'och', 'samt', //
};

/// What a decimal number is of.
const _measures = {
  'person', 'personer', 'pers', 'portion', 'portioner', 'port', 'st', //
  'stycken', 'vuxna', 'barn', 'gäster', 'vänner', 'kompisar',
  'timme', 'timmar', 'timmars', 'tim', 'h', 'dagar', 'veckor',
  'kg', 'kilo', 'g', 'gram', 'hg', 'hekto', 'l', 'liter', 'liters', 'dl', 'cl',
  'ml', 'msk', 'tsk', 'krm', 'kr', 'kronor', 'spänn', 'procent',
  'gånger', 'miljoner', 'tusen',
};
const _minutes = {'min', 'minut', 'minuter'};

/// [read], what is left of [typed] after rewriting, with a [sentenceEnd]
/// after each word that ends a sentence in [typed] and a [decimalPoint] in
/// each decimal number. A word the rewriting took away marks nothing.
String withSentenceEnds(String read, String typed) =>
    _marked(read, typed, (_) => true);

/// [read] with only the decimal numbers of [typed] marked.
String withDecimalPoints(String read, String typed) =>
    _marked(read, typed, (mark) => mark == decimalPoint);

String _marked(String read, String typed, bool Function(String mark) keeps) {
  final marks = _marksOf(typed)..removeWhere((_, mark) => !keeps(mark));
  if (marks.isEmpty) return read;

  final said = _word.allMatches(typed.toLowerCase()).toList();
  final kept = _word.allMatches(read).toList();
  final places = _placesOf(
    [for (final m in said) m[0]!],
    [for (final m in kept) m[0]!],
  );
  final marked = StringBuffer();
  var at = 0;
  for (var i = 0; i < said.length; i++) {
    final mark = marks[i];
    if (mark == null) continue;
    final here = places[i];
    final next = places[i + 1];
    if (mark == decimalPoint) {
      if (here == null || next != here + 1) continue;
      marked.write('${read.substring(at, kept[here].end)}$decimalPoint');
      at = kept[next!].start;
      continue;
    }
    final after = here ?? (next == null ? null : next - 1);
    if (after == null || after < 0 || kept[after].end < at) continue;
    marked.write('${read.substring(at, kept[after].end)}$sentenceEnd');
    at = kept[after].end;
  }
  return '$marked${read.substring(at)}';
}

/// The mark after each word of [typed] that has one, by the word's place.
Map<int, String> _marksOf(String typed) {
  final text = typed.toLowerCase();
  final said = _word.allMatches(text).toList();
  return {
    for (var i = 0; i + 1 < said.length; i++)
      i: ?_markOf(
        said[i][0]!,
        text.substring(said[i].end, said[i + 1].start),
        said[i + 1][0]!,
        said.elementAtOrNull(i + 2)?[0],
      ),
  };
}

String? _markOf(String word, String between, String next, String? afterNext) {
  if (between == '.' && _digits.hasMatch(word) && _digits.hasMatch(next)) {
    return _isDecimal(next, afterNext) ? decimalPoint : sentenceEnd;
  }
  final end = _endMark.firstMatch(between);
  if (end == null) return null;
  if (_leadsOn.contains(word) || _ledTo.contains(next)) return null;
  if (between.trim() != '.' || between.contains('\n')) return sentenceEnd;
  if (_shortened.contains(word)) return null;
  if (_shortPeople.contains(word) && _goesOn.contains(next)) return null;
  return sentenceEnd;
}

/// "3.5 personer", "2.5 kg" and "18.30", but not "vi blir 10.2 glutenfria
/// middagar", where only the space after the full stop is missing.
bool _isDecimal(String decimals, String? unit) =>
    unit == null ||
    _measures.contains(unit) ||
    decimals.length > 1 && !_minutes.contains(unit);

/// Where each word of [said] stands in [kept], as the longest run of words
/// the two have in common.
Map<int, int> _placesOf(List<String> said, List<String> kept) {
  final common = [
    for (var i = 0; i <= said.length; i++) List.filled(kept.length + 1, 0),
  ];
  for (var i = said.length - 1; i >= 0; i--) {
    for (var j = kept.length - 1; j >= 0; j--) {
      common[i][j] = said[i] == kept[j]
          ? common[i + 1][j + 1] + 1
          : max(common[i + 1][j], common[i][j + 1]);
    }
  }
  final places = <int, int>{};
  var i = 0;
  var j = 0;
  while (i < said.length && j < kept.length) {
    if (said[i] == kept[j]) {
      places[i++] = j++;
    } else if (common[i + 1][j] >= common[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return places;
}
