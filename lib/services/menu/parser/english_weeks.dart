/// The ways an English wish names its weeks ("a two week menu", "the next 14
/// days", "this week and next week"). Read for `two_week_reader.dart`; whether
/// they are asked for is judged in `week_mention_judge.dart`. Pure: no I/O.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';

const _start = '(?<![a-zåäö0-9]|[a-zåäö][-–])';
const _end = '(?![a-zåäö0-9]|[-–]+[a-zåäö])';

const _menu =
    '(?:menus?|meals?|meal\\s?plan|plan|food|dinners?|lunch(?:es)?|recipes?|meny|matsedel)$_end';

const _dayNumbers = [
  'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve', 'thirteen', //
  'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen',
  'twenty',
];
const _weekNumbers = ['one', 'two', 'three', 'four'];

final _span =
    '(?:(?:[1-4]|${_weekNumbers.join('|')})[\\s-]*(?:full\\s+|whole\\s+)?weeks?|fortnight|'
    '(?:\\d{1,2}|${_dayNumbers.join('|')})[\\s-]*days?)(?:[\'’]s?)?$_end';
final _led = '(?:(?:for|för|a|the|next|coming|following|upcoming)\\s+)*$_span';

const _thanks = '(?:please|pls|plz|thanks|thank\\s+you|tack)';
const _stop = '[.,;!?:()\\n]';

/// Beside a word for a menu, after "for" or "next", or alone in its part of the
/// wish. What stands between them ("nut free") is not matched, so it stays in
/// the wish.
final _spans = RegExp(
  '$_start(?:$_led(?:\\s+(?:menu|meal\\s?plan)$_end|(?=\\s+(?:[a-z-]+\\s+){0,4}$_menu)|'
  '(?<=$_menu\\s+$_led))|'
  '(?:(?:for|over|during|covering)\\s+)?(?:the\\s+)?(?:next|coming|following|upcoming)\\s+$_span|'
  'for\\s+(?:a\\s+|the\\s+)?$_span|'
  '(?<=(?:^|$_stop|${wordStart}and)\\s*)$_led(?=\\s*(?:$_thanks\\s*)*(?:\$|$_stop)))',
);

/// "This week and next", "this and next week", "next week and the week after".
final _pairs = RegExp(
  '$_start(?:(?:for|over|during|covering)\\s+)?(?:both\\s+)?(?:'
  '(?:this|the\\s+current)\\s+week\\s*(?:and|plus|&|\\+)\\s*(?:also\\s+)?(?:the\\s+)?(?:next|following|coming)(?:\\s+(?:week|one))?|'
  '(?:this|the\\s+current)\\s*(?:and|plus|&|\\+)\\s*(?:the\\s+)?(?:next|following|coming)\\s+week|'
  '(?:this|next)\\s+week\\s*(?:and|plus|&|\\+)\\s*the\\s+(?:week|one)\\s+after(?:\\s+(?:that|next))?|'
  'both\\s+weeks)$_end',
);

Iterable<RegExpMatch> englishWeekPairs(String text) => _pairs.allMatches(text);

/// Each phrase with how many weeks it names.
Iterable<(RegExpMatch, int)> englishWeeks(String text) sync* {
  for (final m in _spans.allMatches(text)) {
    if (_weeksIn(m.group(0)!) case final weeks?) yield (m, weeks);
  }
}

final _digits = RegExp(r'\d+');

int? _weeksIn(String said) {
  final digits = int.tryParse((_digits.firstMatch(said)?.group(0)).orEmpty());
  if (said.contains('day')) {
    // "Seventeen" holds "seven" too, so the last that fits is the number.
    final at = _dayNumbers.lastIndexWhere(said.contains);
    final days = digits ?? (at < 0 ? null : at + DateTime.daysPerWeek);
    return days == null || days < DateTime.daysPerWeek || days > 60
        ? null
        : (days / DateTime.daysPerWeek).ceil();
  }
  final at = _weekNumbers.indexWhere(said.contains);
  return digits ?? (at < 0 ? 2 : at + 1);
}

/// The digits in [m], which would be read as a number of dishes if left.
({int start, int end})? digitsOf(RegExpMatch m) {
  final d = _digits.firstMatch(m.group(0)!);
  return d == null ? null : (start: m.start + d.start, end: m.start + d.end);
}
