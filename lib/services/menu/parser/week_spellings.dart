/// Spells the weeks of a wish the way `two_week_reader.dart` reads them
/// (BUT-2548): "vekcor", "två vecka", "tjugoen dagar" and "inte bara en vecka
/// utan två" become "veckor", "två veckor", "21 dagar" and "... utan två
/// veckor". Pure: no I/O.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';
import 'package:butlery/utils/text/one_slip.dart';

const _s = wordStart;
const _e = wordEnd;

const _weekSlips = ['veckor', 'veckorna'];
final _word = RegExp('[a-zåäö]+');
final _splitTwo = RegExp('${_s}tv\\s+å\\s*(?=veck)');
final _shortBeforeWeeks = RegExp(
  '$_s([a-zåäö]{2,4})(?=\\s+veckor(?:na|s)?$_e)',
);

/// "Två vecka", but not "middag 3 vecka 42".
final _manyOfOne = RegExp(
  '(?<!vecka\\s)$_s(två|tre|fyra|[2-4]|par|några)(?:\\s+hela)?\\s*-?\\s*vecka(?:n|(s))?$_e(?!\\s*(?:\\d|ett$_e))',
);

const _thisWeek = '(?:den\\s+här|denna|nästa)(?:\\s+veckan?)?';

const _not = 'inte\\s+(?:(?:bara|endast|enbart|för|ha|planera)\\s+)*';
const _butRather =
    '(?:\\s+(?:som\\s+vanligt|i\\s+taget|åt\\s+gången|den\\s+här\\s+gången))?'
    '\\s*,?\\s*utan\\s+(?:(?:för|hela|även|i|snarare|hellre|gärna|faktiskt)\\s+)*';
const _one = '(?:en|1)(?:\\s+enda)?';

/// "Inte bara en vecka utan ", before a number with its own "veckor".
const ratherThanOneWeek = '$_not(?:$_one(?:\\s+vecka)?|$_thisWeek)$_butRather';
final _weeksLeftOut = RegExp(
  '$_s$_not(?:$_one\\s+vecka|$_thisWeek)$_butRather(?:två|tre|fyra|[2-4])'
  '(?=\\s*(?:\$|[.,;:!?)\\n]|(?:tack|framåt|framöver|med)$_e))',
);

/// "Inte bara denna vecka utan även nästa", "den här veckan men också nästa".
final _alsoNext = RegExp(
  '$_s(?:inte\\s+(?:bara|endast|enbart)\\s+(?:för\\s+)?)?($_thisWeek)\\s*,?\\s*'
  '(?:utan|men)\\s+(?:(?:även|också)\\s+)(?:för\\s+)?(nästa(?:\\s+vecka)?|veckan\\s+(?:efter|därpå))$_e'
  '(?:\\s+också$_e)?',
);

const _units = [
  'en', 'två', 'tre', 'fyra', 'fem', 'sex', 'sju', 'åtta', 'nio', //
];
final _overTwenty = RegExp(
  '${_s}tjugo\\s?(en|ett|${_units.skip(1).join('|')})$_e|$_s(trettio)$_e',
);

/// "Tjugoen" as "21", up to thirty: the lexicon's number words end at twenty.
String withDigitsOverTwenty(String text) => text.replaceWords(_overTwenty, (m) {
  final unit = m.group(1);
  if (unit == null) return '30';
  return '${21 + (unit == 'ett' ? 0 : _units.indexOf(unit))}';
});

/// [text], in lower case, with its weeks spelled out.
String withWeeksSpelled(String text) => withDigitsOverTwenty(text)
    .replaceWords(_word, (m) {
      final word = m.group(0)!;
      if (word.length < 5) return word;
      return _weekSlips.where((w) => isOneSlip(word, w)).firstOrNull ?? word;
    })
    .replaceWords(_splitTwo, (_) => 'två ')
    .replaceWords(
      _shortBeforeWeeks,
      (m) => isOneSlip(m.group(1)!, 'två') ? 'två' : m.group(0)!,
    )
    .replaceWords(
      _manyOfOne,
      (m) => '${m.group(1)} veckor${m.group(2).orEmpty()}',
    )
    .replaceWords(_weeksLeftOut, (m) => '${m.group(0)} veckor')
    .replaceWords(_alsoNext, (m) => '${m.group(1)} och ${m.group(2)}');
