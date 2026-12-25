/// Takes what a wish says about leftovers as middag out of its text (BUT-2540):
/// "rester på onsdag", "dubbel sats", "inga rester". Pure: no I/O.
///
/// Leftovers for lunch, "dubbel sats till frysen" and food already in the
/// fridge are something else, and stay for the parser as written.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/menu/leftover_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';

const _l = wordStart;
const _r = wordEnd;

const _rest = '(?:matrester(?:na)?|rester(?:na)?|restmat|lite\\s+rester)';
const _oneDay = '(?:dag|kväll|middag|gång)(?:en)?';
const _days =
    '(?:dagar(?:na)?|kvällar(?:na)?|middagar(?:na)?|gånger(?:na)?|ggr)';
const _dayName =
    '(?:mån|man|tis|ons|tors|tor|fre|lör|lor|sön|son)'
    '(?:dag(?:ens?|ar|s)?(?:\\s?(?:kväll(?:en)?|middag(?:en)?|mat))?)?$_r';
const _more = '(?:\\s*(?:,|och|o|å|samt|&)\\s*(?:på\\s+)?$_dayName)*';
const _onDays = '(?:(?:på|till|om|under)\\s+)?((?:$_dayName)$_more)';
const _fromDay =
    '(?:\\s+(?:från|efter|av)\\s+(?:$_dayName)(?:\\s+(?:middag|mat)(?:en)?)?)?';
const _eat =
    '(?:(?:äter|äta|ha|har|kör|köra|tar|ta|vill|gärna|bara|värma|värmer|gillar|att)\\s+){0,5}';
const _weWant =
    '(?:(?:kanske|(?:släng|lägg|planera)\\s+in|räkna\\s+med)\\s+)?(?:(?:vi|jag)\\s+)?$_eat'
    '(?:(?:vi|jag)\\s+)?$_eat';
const _restDay = 'rest(?:dag|kväll|middag|mat|mål)(?:ar|en)?';
const _some = '(?:$_rest|$_restDay|(?:gårdagens|dagen\\s+innans)\\s+rester)';

/// "Kan söndagens middag bli rester", "tisdagen får vara restdag".
const _becomes =
    '(?:(?:kan|får|ska|skulle|vill|bara|gärna)\\s+){0,4}(?:(?:vi|jag|det)\\s+)?'
    '(?:(?:bara|gärna)\\s+){0,2}'
    '(?:vara|bli|blir|är|tar|kör|äter|ha|har|värma|värmer)\\s+(?:(?:vi|det|på|upp|gärna)\\s+){0,4}';

/// "Inga rester för barnen vägrar": what follows is another matter.
const _because = 'för\\s+(?:vi|jag|barnen|ungarna|det|att|min|mina|vår|våra)';

const _ends =
    '(?=\\s*(?:\$|[,;.!])|\\s+(?:och|o|å|samt|men|fast|plus|utan|med|övriga|resten|andra|så|$_because)$_r)';

const _cook = '(?:(?:laga|gör|göra|lagar|kör|köra|vi|jag|vill)\\s+){0,4}';
const _double =
    '(?:dubbel\\s+sats|dubbla\\s+satser|dubbelsats(?:er)?|dubbel\\s+portion|'
    'dubbla\\s+portioner|dubbla\\s+receptet)';

const _nextDay =
    '(?:(?:dagen|kvällen)\\s+(?:efter|därpå)(?:\\s+(?:med|också))?|'
    'nästa\\s+(?:dag|kväll)(?:\\s+(?:med|också))?|en\\s+(?:gång|kväll|dag|middag)\\s+till)';

/// "Så det räcker två kvällar", "så vi har middag dagen efter".
const _lasts =
    '(?:så\\s+)?(?:att\\s+)?(?:(?:det|den|maten|vi|som)\\s+){0,3}'
    '(?:(?:räcker|blir|har|slipper|laga|kan|äta|det|vi)\\s+){1,5}'
    '(?:(?:till|i|för|middag|mat|också)\\s+){0,3}'
    '(?:(?:två|2)\\s+(?:dagar|kvällar|middagar)|'
    '$_nextDay)';

/// The same with no bigger batch named, where "vi har två middagar" and "det
/// räcker två kvällar" count the week's dishes: the food has to be what lasts.
const _foodLasts =
    '(?:så|som|att)\\s+(?:(?:att|det|den|maten|vi)\\s+){0,3}(?:'
    'räcker\\s+(?:(?:till|i|för|middag|mat|också)\\s+){0,3}'
    '(?:(?:två|2)\\s+(?:dagar|kvällar|middagar)|$_nextDay)|'
    '(?:(?:blir|har|slipper|laga|kan|äta|det|vi)\\s+){1,5}'
    '(?:(?:till|i|för|middag|mat|också)\\s+){0,3}$_nextDay)';

/// Small words a wish about leftovers may end on.
const _softEnds =
    '(?:\\s+(?:då|också|nånstans|någonstans|tack|pls|snälla|alls|behövs|hemma|ibland|den\\s+här\\s+gången|räcker(?:\\s+bra)?|i\\s+veckan|om\\s+det\\s+går|'
    'nån\\s+gång|någon\\s+gång|(?:nån|någon)\\s+$_oneDay|den\\s+här\\s+veckan|denna\\s+vecka|(?:vore|hade\\s+varit)\\s+'
    '(?:skönt|bra|gott|kul|toppen|perfekt)|funkar(?:\\s+bra)?|går\\s+bra|'
    'är\\s+(?:bra|ok|okej|gott)))*$_ends';

enum _Kind { off, days, count, some, cookTimes, batch }

class _Phrase {
  const _Phrase(this.kind, this._pattern, {this.saysNo = false});

  final _Kind kind;
  final String _pattern;
  final bool saysNo;

  RegExp build(String number) =>
      RegExp('$_l(?:${_pattern.replaceAll('#', '($number)')})');
}

/// In order: a longer phrase before the shorter one it holds.
const _phrases = [
  _Phrase(
    _Kind.off,
    '(?:(?:vi|jag)\\s+)?(?:(?:vill|gillar|äter|vill\\s+vi)\\s+)?'
    '(?:inga|ingen|inte\\s+(?:(?:ha|äta|några|nåra)\\s+){0,3}|ej|utan|slipp(?:a|er)?|'
    'skippa|hoppa\\s+över|undvik)\\s*(?:ha\\s+|äta\\s+)?(?:några\\s+)?'
    '(?:$_rest|rest(?:dag|kväll|middag|rätt|mål)(?:ar|er)?)'
    '(?:\\s+(?:i\\s+veckan|den\\s+här\\s+veckan|denna\\s+vecka|som\\s+middag|'
    'till\\s+middag|$_onDays))?$_softEnds',
    saysNo: true,
  ),
  _Phrase(
    _Kind.off,
    '(?:(?:vi|jag)\\s+)?(?:är\\s+)?(?:så\\s+)?(?:trött|trötta|less)\\s+på\\s+'
    '$_rest(?:\\s+så\\s+skippa\\s+(?:det|dem))?$_ends',
    saysNo: true,
  ),
  _Phrase(
    _Kind.off,
    '$_rest\\s+(?:(?:funkar|går|passar|är)\\s+)?(?:inte|ej|nej\\s+tack)'
    '(?:\\s+(?:bra|för\\s+oss|för\\s+mig|ok|okej|något\\s+för\\s+oss)){0,3}$_ends',
    saysNo: true,
  ),
  _Phrase(
    _Kind.off,
    '(?:(?:vi|jag)\\s+)?(?:vill\\s+)?(?:inte|ej|slippa|slipper)\\s+'
    '(?:(?:vill|ha|äta)\\s+){0,3}samma\\s+(?:sak|mat|rätt|middag)\\s+(?:två|2|flera)\\s+'
    '(?:gånger|dagar|kvällar)(?:\\s+i\\s+rad)?$_ends',
    saysNo: true,
  ),
  _Phrase(
    _Kind.days,
    '$_weWant(?:(?:en|ett)\\s+)?(?:$_rest|$_oneDay\\s+med\\s+$_rest|'
    'rest(?:dag|kväll|middag)(?:ar)?)$_fromDay\\s+$_onDays$_r',
  ),
  _Phrase(
    _Kind.days,
    '(?:kan\\s+)?(?:(?:på|till)\\s+)?((?:$_dayName)$_more)\\s+$_becomes$_some'
    '$_fromDay$_softEnds',
  ),
  _Phrase(
    _Kind.days,
    '(?:(?:på|till)\\s+)?((?:$_dayName)$_more)\\s*[:=]?\\s*'
    '(?:(?:vill|ska|blir|är)\\s+(?:det\\s+)?)?$_weWant(?:med\\s+)?$_rest'
    '$_fromDay$_softEnds',
  ),
  _Phrase(
    _Kind.count,
    '#\\s+av\\s+(?:kvällarna|dagarna|middagarna|dem|dom)\\s+$_becomes$_some'
    '$_softEnds',
  ),
  _Phrase(
    _Kind.count,
    '(?:varav|och|o|samt|plus)\\s+#\\s+(?:(?:$_oneDay|$_days)\\s+)?(?:(?:med|av|är|blir|kan\\s+vara|'
    'ska\\s+vara|får\\s+vara)\\s+)?(?:$_rest|rest(?:dagar|dag|kvällar|kväll|'
    'middagar|middag))$_ends',
  ),
  _Phrase(
    _Kind.count,
    '$_weWant#\\s+(?:$_oneDay|$_days)\\s+(?:med|av|blir|är|kan\\s+vara|får\\s+gärna\\s+vara|där\\s+vi\\s+(?:bara\\s+)?(?:tar|äter)|'
    'ska\\s+vara|får\\s+vara)\\s+$_rest$_softEnds',
  ),
  _Phrase(
    _Kind.count,
    '$_weWant#\\s+(?:$_oneDay|$_days)\\s+(?:$_eat(?:vi\\s+)?)$_rest$_softEnds',
  ),
  _Phrase(
    _Kind.count,
    '$_weWant#\\s+rest(?:dagar|dag|kvällar|kväll|middagar|middag|mål)'
    '(?:\\s+(?:till|som)\\s+middag)?$_softEnds',
  ),
  _Phrase(
    _Kind.count,
    '$_weWant$_rest\\s+(?:till\\s+middag\\s+)?#\\s+(?:$_oneDay|$_days)'
    '(?:\\s+(?:i\\s+veckan|per\\s+vecka))?$_softEnds',
  ),
  _Phrase(
    _Kind.cookTimes,
    '(?:(?:vi|jag)\\s+)?(?:(?:vill|kan|hinner|orkar|ska|bara|endast|gärna|max|att|behöva|'
    'helst|vi|jag)\\s+){0,6}(?:laga|lagar|lagat|kockar|stå\\s+vid\\s+spisen)\\s+(?:(?:mat|middag|bara|max|högst|'
    'endast|vi|jag)\\s+){0,4}#\\s+(?:gång(?:er)?|ggr)'
    '(?:\\s+(?:i\\s+veckan|per\\s+vecka|den\\s+här\\s+veckan|denna\\s+vecka))?'
    '$_ends',
  ),
  _Phrase(
    _Kind.cookTimes,
    '(?:bara\\s+)?#\\s+(?:matlagningstillfällen|matlagningar|kok)'
    '(?:\\s+(?:i\\s+veckan|per\\s+vecka))?$_softEnds',
  ),
  _Phrase(
    _Kind.batch,
    '$_cook(?:#\\s+)?(?:$_double|dubbelt)(?:\\s+av\\s+(?:en|någon)\\s+'
    '(?:rätt|middag))?(?:\\s+(?:en|nån|någon)\\s+$_oneDay)?(?:\\s+$_lasts)?'
    '(?!\\s+så$_r)$_ends',
  ),
  _Phrase(
    _Kind.batch,
    '$_cook(?:(?:lite|en)\\s+)?(?:extra(?:\\s+(?:mycket|mat))?|mer|större\\s+sats|'
    'stor\\s+sats)(?:\\s+(?:en|nån|någon)\\s+$_oneDay)?\\s+$_lasts$_ends',
  ),
  _Phrase(
    _Kind.batch,
    '$_cook(?:(?:mat|en\\s+rätt|något)\\s+)?$_foodLasts$_ends',
  ),
  _Phrase(
    _Kind.some,
    '$_weWant(?:det\\s+får\\s+gärna\\s+bli\\s+)?(?:(?:med|gärna|helst|(?:en|någon|nån)\\s+$_oneDay\\s+med|en|lite)\\s+){0,4}'
    '$_some(?:\\s+(?:till\\s+middag|som\\s+middag|i\\s+veckan))?$_softEnds',
  ),
];

final _day = RegExp('$_l(mån|man|tis|ons|tors|tor|fre|lör|lor|sön|son)');
const _weekdays = {
  'mån': 1, 'man': 1, 'tis': 2, 'ons': 3, 'tors': 4, 'tor': 4, //
  'fre': 5, 'lör': 6, 'lor': 6, 'sön': 7, 'son': 7,
};

/// A lone "rester" asks for some only where a part of the wish begins:
/// "använda rester" and "spara rester" are about other food.
final _partStart = RegExp(
  '(?:^|[,;.!]|$_l(?:och|o|å|samt|plus|men|med))\\s*\$',
);

/// "Glutenfritt men inga rester" leaves a "men" that joins nothing.
final _loneBut = RegExp('^\\s*men\\s|\\s+men(?=\\s*(?:\$|[,;]))');

final _reasonNext = RegExp('^\\s+$_because$_r');

/// "Högst en dag med rester" sets a limit, and asks for none.
final _limited = RegExp(
  '$_l(?:högst|max|maximalt|som\\s+mest|inte\\s+(?:mer|fler)\\s+än)\\s[^,;.!]*\$',
);

/// "5 olika middagar", "olika rätter varje kväll": every middag is cooked.
/// The words stay in the text, where the parser reads the count.
final _different = RegExp(
  '$_l(?:(?:middagar|rätter),?\\s+alla\\s+olika|olika\\s+(?:middagar|middagsrätter|rätter|maträtter)|'
  '(?:ny|olika)\\s+(?:mat|middag|middagar|rätt|rätter)\\s+varje\\s+'
  '(?:dag|kväll))$_r',
);

/// [text] without the phrases read, and what they ask for.
({String text, LeftoverWish wish}) readLeftovers(
  String text,
  Lexicon lexicon,
  List<TraceEntry> understood,
) {
  final numbers = lexicon.of(LexiconCategory.numbers);
  final words = numbers.keys.map(RegExp.escape).toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final number = ['\\d+', ...words].join('|');
  final isNo = refusalWordsOf(lexicon);

  var working = text;
  var off = false;
  final days = <int>{};
  int? count;
  int? cookTimes;

  for (final phrase in _phrases) {
    final re = phrase.build(number);
    var from = 0;
    while (from < working.length) {
      final m = re.allMatches(working, from).firstOrNull;
      if (m == null) break;
      if (m.end == m.start ||
          (phrase.kind != _Kind.cookTimes &&
              _limited.hasMatch(working.substring(0, m.start))) ||
          (phrase.kind == _Kind.some &&
              !_partStart.hasMatch(working.substring(0, m.start))) ||
          !mayTakePhrase(
            working,
            m,
            phrase.saysNo && !_reasonNext.hasMatch(working.substring(m.end)),
            isNo,
          )) {
        from = m.start + 1;
        continue;
      }
      final said = m.groupCount > 0 ? m.group(1) : null;
      final n = said == null || phrase.kind == _Kind.days
          ? 1
          : readWishNumber(said) ?? int.tryParse(numbers[said].orEmpty()) ?? 1;
      switch (phrase.kind) {
        case _Kind.off:
          off = true;
        case _Kind.days:
          days.addAll([
            for (final d in _day.allMatches(said.orEmpty()))
              _weekdays[d.group(1)]!,
          ]);
        case _Kind.count:
          count = (count ?? 0) + n;
        case _Kind.batch:
          count = (count ?? 0) + n;
        case _Kind.some:
          count ??= 1;
        case _Kind.cookTimes:
          cookTimes = n;
      }
      understood.add(
        TraceEntry(label: m.group(0)!.trim(), category: TraceCategory.novelty),
      );
      working = withoutPhrase(working, m, '');
      from = 0;
    }
  }

  if (!identical(working, text)) {
    working = working.replaceAll(_loneBut, ' ');
  }
  final asks = days.isNotEmpty || count != null || cookTimes != null;
  return (
    text: identical(working, text) ? text : tidyWish(working),
    wish: LeftoverWish(
      off: !asks && (off || _different.hasMatch(text)),
      days: days,
      // "Rester på onsdag, dubbel sats" is one evening said twice.
      count: count != null && count <= days.length ? null : count,
      cookTimes: cookTimes,
    ),
  );
}
