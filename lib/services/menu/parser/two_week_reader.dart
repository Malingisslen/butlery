/// Reads how many weeks a wish asks for ("meny för två veckor") and takes the
/// words out of it (BUT-2548), so "två" is not read as two dishes. Weeks that
/// only say when something was or will be ("för två veckor sedan", "räcker i
/// två veckor") ask for nothing. Pure: no I/O.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';
import 'package:butlery/services/menu/parser/week_mention_judge.dart';
import 'package:butlery/utils/text/one_slip.dart';

/// [weeks] is 1 or 2, the most the app fills at a time, and [asked] the number
/// when more was asked for. [text] is the wish without the words, or as it was
/// typed when it names no number of weeks; [said] is those words.
typedef WeeksWish = ({String text, int weeks, int? asked, String? said});

/// Reads [prompt] before anything else does, while its full stops still tell
/// one sentence from the next.
WeeksWish readWeeks(String prompt, Lexicon lexicon) =>
    _WeeksReader(prompt, lexicon).read();

const _s = wordStart;
const _e = wordEnd;

class _WeeksReader {
  _WeeksReader(String prompt, this._lexicon)
    : _prompt = prompt,
      _numbers = WishNumbers.of(_lexicon) {
    _text = _spelled(prompt.toLowerCase());
  }

  final String _prompt;
  final Lexicon _lexicon;
  final WishNumbers _numbers;
  late final String _text;

  static const _vague = {
    'ett par': 2, 'par': 2, 'några': 3, 'nagra': 3, 'flera': 3, //
  };

  late final String _number =
      '(?:${[..._vague.keys, _numbers.pattern].join('|')})';

  int? _valueOf(String said) => _vague[said] ?? _numbers.read(said);

  WeeksWish read() {
    final mentions = _mentions();
    if (mentions.isEmpty) return _asTyped;
    for (final m in mentions) {
      judgeWeekMention(_text, m);
    }
    final chosen = _chosen(mentions);
    final weeks = chosen?.weeks ?? 1;
    final text = _without(mentions, isTwo: weeks > 1);
    if (text == null && weeks == 1) return _asTyped;
    return (
      text: text == null ? _prompt : tidyWish(text),
      weeks: weeks > 1 ? 2 : 1,
      asked: weeks > 2 ? weeks : null,
      said: weeks > 1 ? chosen!.match.group(0)!.trim() : null,
    );
  }

  WeeksWish get _asTyped => (text: _prompt, weeks: 1, asked: null, said: null);

  // --- Finding the words ---

  static const _weekSlips = ['veckor', 'veckorna'];
  static final _word = RegExp('[a-zåäö]+');
  static final _splitTwo = RegExp('${_s}tv\\s+å\\s*(?=veck)');
  static final _shortBeforeWeeks = RegExp(
    '$_s([a-zåäö]{2,4})(?=\\s+veckor(?:na|s)?$_e)',
  );

  /// [text] with "vekcor" as "veckor" and "tvp veckor" as "två veckor".
  static String _spelled(String text) => text
      .replaceAllMapped(_word, (m) {
        final word = m.group(0)!;
        if (word.length < 5) return word;
        return _weekSlips.where((w) => isOneSlip(word, w)).firstOrNull ?? word;
      })
      .replaceAll(_splitTwo, 'två ')
      .replaceAllMapped(
        _shortBeforeWeeks,
        (m) => isOneSlip(m.group(1)!, 'två') ? 'två' : m.group(0)!,
      );

  // Only words known whole are taken out: what else is joined to a week may be
  // a diet or an allergy ("tvåveckors-nötfritt", "vegoveckan").
  static const _start = '(?<![a-zåäö0-9]|[a-zåäö][-–])';
  static const _end = '(?![a-zåäö0-9]|[-–]+[a-zåäö])';
  static const _menuEnding =
      '(?:meny(?:n|er|erna)?|matsedel(?:n)?|matsedlar(?:na)?|mat|matlista|'
      '(?:mat)?schema(?:t|n)?|(?:mat)?plan(?:en|er)?|(?:mat)?planering(?:en)?|'
      'period(?:en|er)?)';
  static const _weeksNoun =
      '(?:veckor(?:na|s)?(?:-?$_menuEnding)?|matveckor(?:na)?|'
      'vecko(?:menyer|scheman|matsedlar))$_end';
  static const _weekNoun = '(?:vecka|veckas|v(?!\\s*\\d))$_end';
  static const _dayNoun = '(?:dagar(?:na|s)?(?:-?$_menuEnding)?|dar|dygn)$_end';
  static const _plainWords =
      '(?:hela?|enda|fulla|kommande|närmaste|närmsta|nästa|följande|nästkommande|'
      'extra|vanliga?|stycken|st|lugna?|olika|ny|bra)';
  static const _passedWords = '(?:senaste|förra|gångna|tidigare|föregående)';

  /// "Vegetariska", "lyxiga": stays in the wish while the number before it
  /// goes, so what the number may count ("rätterna", "vuxna") is not one.
  static const _kind =
      '(?!(?:[a-zåäö]*(?:arna|erna|orna)|vuxna)\\s)[a-zåäö]+[ae]';
  static const _lead =
      '(?:(?:det\\s+(?:är|blir)|alltså|dvs)\\s+)?'
      '(?:(?:för|till|i|på|under|av|över)\\s+)?(?:(?:de|dom|den)\\s+)?'
      '(?:(?:kommande|närmaste|närmsta|nästa|följande)\\s+)?';
  static const _tail =
      '(?:\\s+(?:framåt|framöver|frammåt|i\\s+rad|i\\s+sträck)$_end)?'
      '(?<short>\\s+(?:räcker|duger)\\s+inte$_end)?';

  RegExp _countedAfter(String lead) => RegExp(
    '$_start(?<lead>$lead)(?<n>$_number)\\s*-?\\s*(?!$_number\\s)'
    '(?:(?<adj>$_plainWords|$_passedWords|$_kind(?=\\s+$_weeksNoun))\\s+)?'
    '(?:(?<week>$_weeksNoun|$_weekNoun)|(?<day>$_dayNoun))$_tail',
  );

  /// "Två veckor", "2v", "tvåveckorsmeny", "14 dagar".
  late final _counted = _countedAfter(
    '(?:inte\\s+(?:bara\\s+)?(?:en|1)\\s+vecka\\s+utan\\s+)?$_lead',
  );

  /// "En eller två veckor" and "2-3 veckor" count as the last number.
  late final _countedRange = _countedAfter(
    '$_lead(?<low>$_number)\\s*(?:-|–|eller|till)\\s*',
  );

  static final _oneAndAHalf = RegExp(
    '$_start$_lead(?:en\\s+och\\s+en\\s+halv|1[,.]5)\\s+vecka$_end$_tail',
  );

  static const _next =
      '(?:nästa|nästnästa|kommande|nästkommande|följande)(?:\\s+vecka)?$_end';
  static const _calendarWeek =
      '(?:jul|jullovs|nyårs|mellandags|påsk|påsklovs|sportlovs|höstlovs|lovs?|'
      'midsommar|semester|arbets|skol)veckan';

  /// "Den här och nästa vecka", "nästa vecka och veckan efter".
  static final _pair = RegExp(
    '$_start$_lead(?:(?:hela\\s+|resten\\s+av\\s+)?'
    '(?:(?:den\\s+här|denna)(?:\\s+veckan?)?|nästa(?:\\s+vecka)?|'
    '(?:den\\s+)?(?:veckan|$_calendarWeek))'
    '\\s+(?:och|o|samt|plus|\\+|&)\\s+(?:(?:även|också|hela|sen|sedan)\\s+)*'
    '(?:$_next|$_calendarWeek$_end|veckan\\s+(?:efter|därpå|därefter)(?:\\s+de[tn])?$_end)'
    '|(?:båda|bägge)\\s+veckorna$_end)$_tail',
  );

  static const _and = '\\s*(?:och|o|samt|till|,|&|\\+|-|–)\\s*';
  static const _weekSaid = '(?:vecka|v)\\.?\\s*';
  static const _countsNothing =
      '(?!\\s*(?:(?!(?:med|utan|och)\\s)[a-zåäö]+\\s+)?[a-zåäö]*'
      '(?:middag|lunch|rätt|frukost|vux|barn|pers|portion|gäst))';
  static const _runEnds =
      '(?=\\s*(?:\$|[.,;!?:)\\n]|(?:tack|pls|snälla|framåt|framöver)$_end|'
      'för\\s+\\d+\\s*(?:pers|vux|barn)))';

  /// "Vecka 2 och 3", "v 2 och v 3", "v. 2-4". A number that does not say
  /// "vecka" itself may be dishes ("vecka 42, 3 vegetariska"), so it is a week
  /// only where nothing follows that it could count.
  late final _numbered = RegExp(
    '$_start(?<!$_s(?:$_number|per|varje|varannan|denna|nästa|här)\\s*)'
    '(?:(?:för|till|i|på|under|av|över)\\s+)?(?:veckorna|veckor|vecka|v)\\.?\\s*'
    '(?<from>\\d{1,2})(?<rest>'
    '[-–]\\d{1,2}$_end$_countsNothing'
    '|(?:$_and(?:$_weekSaid)?\\d{1,2}$_end)+$_runEnds'
    '|(?:$_and$_weekSaid\\d{1,2}$_end)+)$_tail',
  );
  static final _numberedItem = RegExp('(vecka|v)?\\.?\\s*(\\d+)');
  static final _rangeSign = RegExp('-|–|till');

  static final _month = RegExp(
    '$_start$_lead(?:(?:(?:en|1)\\s+)?hel(?:a)?\\s+månad(?:en)?|(?:en|1)\\s+månad|'
    'månads-?$_menuEnding)$_end$_tail',
  );
  late final _months = RegExp(
    '$_start$_lead(?<n>$_number)\\s+månader$_end$_tail',
  );

  /// The number of weeks "vecka 52 till 1" names, null when the numbers cannot
  /// all be weeks that follow each other.
  static int? _weeksNumbered(RegExpMatch m) {
    var last = int.parse(m.namedGroup('from')!);
    final rest = m.namedGroup('rest')!;
    final items = _numberedItem.allMatches(rest).toList();
    var span = 1;
    for (final item in items) {
      final week = int.parse(item.group(2)!);
      if (last < 1 || last > 53 || week < 1 || week > 53) return null;
      // A new year may come between.
      final step = week > last ? week - last : week + 52 - last;
      if (step > _nearWeeks && item.group(1) == null) return null;
      span += step;
      last = week;
    }
    return _rangeSign.hasMatch(rest) ? span : items.length + 1;
  }

  static const _nearWeeks = 8;

  List<WeekMention> _mentions() {
    final found = <WeekMention>[];
    void add(WeekMention m) {
      if (found.every((f) => m.end <= f.start || m.start >= f.end)) {
        found.add(m);
      }
    }

    for (final m in _pair.allMatches(_text)) {
      add(WeekMention(m, 2));
    }
    for (final m in _numbered.allMatches(_text)) {
      final weeks = _weeksNumbered(m);
      if (weeks != null) add(WeekMention(m, weeks));
    }
    for (final m in _oneAndAHalf.allMatches(_text)) {
      add(WeekMention(m, 2));
    }
    for (final m in _month.allMatches(_text)) {
      add(WeekMention(m, 4));
    }
    for (final m in _months.allMatches(_text)) {
      final value = _valueOf(m.namedGroup('n')!);
      if (value != null) add(WeekMention(m, value * 4));
    }
    for (final m in [
      // "4 - två veckor" is two weeks and four of something else.
      ..._countedRange
          .allMatches(_text)
          .where(
            (m) =>
                (_valueOf(m.namedGroup('low')!) ?? 0) <
                (_valueOf(m.namedGroup('n')!) ?? 0),
          ),
      ..._counted.allMatches(_text),
    ]) {
      final weeks = _weeksOf(m);
      if (weeks == null) continue;
      final lead = m.namedGroup('lead')!;
      final low = m.groupNames.contains('low') ? m.namedGroup('low') : null;
      final at = m.start + lead.length;
      add(
        WeekMention(
          m,
          weeks,
          number: (
            start: low == null ? at : m.start + lead.lastIndexOf(low),
            end: at + m.namedGroup('n')!.length,
          ),
        ),
      );
    }
    if (found.isEmpty) return found;
    _bare(found).forEach(add);
    return found..sort((a, b) => a.start.compareTo(b.start));
  }

  int? _weeksOf(RegExpMatch m) {
    final value = _valueOf(m.namedGroup('n')!);
    if (value == null || value < 1) return null;
    final week = m.namedGroup('week');
    if (week == null) {
      // Fewer days than a week is some of its days.
      return value < 7 || value > 60 ? null : (value / 7).ceil();
    }
    final isSingular = week == 'vecka' || week == 'veckas';
    if (isSingular && value != 1 || value > 52) return null;
    return value;
  }

  static const _smallWords =
      '(?:nej|nä|nja|ja|jo|eller|jag|vi|menar|förresten|inte|ej|gör|ta|tar|kör|det|'
      'räcker|blir|bara|endast|med|på|hellre|helst|istället|i\\s+stället|idag|i\\s+dag|nu|'
      'den|här|gången|tack|just|utan|alltså|dvs|vill|ha|bra|fint|snarare|'
      'förlåt|vänta|ursäkta|st|stycken|pls|snälla)';
  late final _bareClause = RegExp(
    '^\\s*(?:$_smallWords\\s+)*(?<n>$_number)(?:\\s+$_smallWords)*\\s*\$',
  );

  /// "Två veckor räcker inte, gör tre": a part that says only a number is
  /// about the weeks named before it.
  Iterable<WeekMention> _bare(List<WeekMention> found) sync* {
    final first = found.map((m) => m.start).reduce((a, b) => a < b ? a : b);
    var from = 0;
    for (final stop in [
      ...weekClauseBreak.allMatches(_text).map((m) => m),
      null,
    ]) {
      final end = stop?.start ?? _text.length;
      if (from > first) {
        final clause = _text.substring(from, end);
        final m = _bareClause.firstMatch(clause);
        final value = m == null ? null : _valueOf(m.namedGroup('n')!);
        if (value != null && value > 0) {
          final whole = RegExp(
            RegExp.escape(clause.trim()),
          ).allMatches(_text, from).first;
          final at = whole.start + clause.trim().indexOf(_asWord(m!));
          yield WeekMention(
            whole,
            value,
            number: (start: at, end: at + m.namedGroup('n')!.length),
            isBare: true,
          );
        }
      }
      from = stop?.end ?? end;
    }
  }

  static RegExp _asWord(RegExpMatch m) =>
      RegExp('$_s${RegExp.escape(m.namedGroup('n')!)}$_e');

  static final _namesOneWeek = RegExp(
    '(?<!$_s(?:i|per|varje|om)\\s)$_s(?:(?:nästa|den\\s+här|denna)\\s+veckan?|veckan|'
    'veckomeny[a-zåäö]*|vecka\\s+(?:ett|en|\\d+))$_e',
  );

  /// The last weeks asked for stand, and a single week named after two only
  /// when it takes them back: "en räcker", not "en vecka med fisk och en vecka
  /// med kött".
  WeekMention? _chosen(List<WeekMention> mentions) {
    WeekMention? chosen;
    final asked = mentions.where((m) => m.kind == WeekMentionKind.asked);
    final sharesOut = asked.where((m) => m.weeks == 1 && !m.isBare).length > 1;
    for (final m in asked) {
      if (chosen == null || m.weeks > 1 || m.changesMind && !sharesOut) {
        chosen = m;
      }
    }
    if (chosen != null) return chosen;
    final told = mentions
        .where((m) => m.kind == WeekMentionKind.told)
        .lastOrNull;
    if (told == null) return null;
    final others = _text.replaceRange(told.start, told.end, ' ');
    return _namesOneWeek.hasMatch(others) ? null : told;
  }

  // --- Taking the words out ---

  static final _compound = RegExp(
    '^(?:veckors|dagars)-?(?:meny|matsedel|schema|plan|period)',
  );
  static final _perWeek = RegExp(
    '$_start(?:(?:per|varje|i\\s+varje|vardera)\\s+vecka|i\\s+varje(?=\\s*(?:\$|[,.])))$_end',
  );
  static final _times = RegExp('$_s(?:gång|gånger)\\s*\$');
  static final _plainBefore = RegExp('^$_plainWords\$');

  /// What is left in front once the weeks are gone: "meny för två veckor med
  /// fisk" is "fisk".
  static final _openWith = RegExp(
    '^[\\s.,]*(?:(?:en\\s+)?(?:meny|matsedel)$_end[\\s.,!?]*)?(?:med\\s+)?',
  );

  /// The wish without its weeks, null when it says none that could be read as
  /// a number of dishes. Where taking a phrase out could move a no, only its
  /// number goes and the rest keeps the words apart.
  String? _without(List<WeekMention> mentions, {required bool isTwo}) {
    final isNo = refusalWordsOf(_lexicon);
    var text = _text;
    var changed = false;
    for (final m in mentions.reversed) {
      if (m.weeks == 1 && !isTwo && !m.isBare) continue;
      final number = m.number;
      final isTaken = m.isBare
          ? _endsSentence(m.end) || !m.saysNot
          : (m.kind != WeekMentionKind.elsewhere ||
                    m.match.namedGroup('short') != null) &&
                (mayTakePhrase(text, m.match, false, isNo) ||
                    _isLastWords(m, isNo));
      if (isTaken) {
        text = withoutPhrase(text, m.match, _standIn(m));
      } else if (number != null) {
        final next = _andAfter.firstMatch(text.substring(m.end));
        // "Utan nötter och två veckor och mjölk" is one list without them.
        text =
            m.kind != WeekMentionKind.elsewhere &&
                next != null &&
                _andBefore.hasMatch(text.substring(0, m.start)) &&
                const {'', 'meny'}.contains(_standIn(m))
            ? text.replaceRange(m.start, m.end + next.end, '')
            : text.replaceRange(number.start, number.end, ' ');
      } else {
        continue;
      }
      changed = true;
    }
    if (!changed) return null;
    if (isTwo) {
      for (final m in _perWeek.allMatches(text).toList().reversed) {
        if (_times.hasMatch(text.substring(0, m.start))) continue;
        if (mayTakePhrase(text, m, false, isNo)) {
          text = withoutPhrase(text, m, '');
        }
      }
    }
    return text.replaceFirst(_openWith, '');
  }

  static final _andBefore = RegExp('$_s(?:och|samt|plus)\\s+\$');
  static final _andAfter = RegExp('^\\s+(?:och|samt|plus)\\s+');

  static final _onlyThanks = RegExp(
    r'^[\s.,!?]*(?:tack|pls|snälla)?[\s.,!?]*$',
  );

  /// Nothing follows that "utan nötter i två veckor" could lose its no to.
  bool _isLastWords(WeekMention m, bool Function(String) isNo) {
    if (!_onlyThanks.hasMatch(_text.substring(m.end))) return false;
    final before = _word.allMatches(_text.substring(0, m.start)).lastOrNull;
    return before != null && !isNo(before.group(0)!);
  }

  bool _endsSentence(int at) =>
      RegExp(r'^\s*(?:$|[.!?\n])').hasMatch(_text.substring(at));

  /// What the phrase said besides the weeks: "två vegetariska veckor" is still
  /// vegetarian, and "en tvåveckorsmeny" still a menu.
  String _standIn(WeekMention m) {
    if (!m.match.groupNames.contains('adj')) return '';
    final adj = m.match.namedGroup('adj').orEmpty().trim();
    final noun = m.match.namedGroup('week') ?? m.match.namedGroup('day')!;
    return [
      if (adj.isNotEmpty && !_plainBefore.hasMatch(adj)) adj,
      if (_compound.hasMatch(noun)) 'meny',
    ].join(' ');
  }
}
